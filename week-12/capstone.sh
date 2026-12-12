#!/usr/bin/env bash
# Build, test, and tear down the Week 12 environment from WSL at the repo root.
#
#   bash week-12/capstone.sh up        terraform apply + first image, from nothing
#   bash week-12/capstone.sh drill     AZ failure drill for the DR runbook
#   bash week-12/capstone.sh graphs    save dashboard graphs as PNGs
#   bash week-12/capstone.sh cost      last 7 days of cost by service (credits left out)
#   bash week-12/capstone.sh down      terraform destroy
set -euo pipefail

REGION=us-east-1
NAME=propertylite
CLUSTER=$NAME-cluster
HERE="$(cd "$(dirname "$0")" && pwd)"
TF="terraform -chdir=$HERE/terraform"
export AWS_DEFAULT_REGION=$REGION

log() { echo "[$(date +%H:%M:%S)] $*"; }
url() { echo "http://$(aws elbv2 describe-load-balancers --names $NAME-alb --query 'LoadBalancers[0].DNSName' --output text)"; }

# The ECR repo has to exist and have an image before the services can start,
# so the first apply only makes the repo.
up() {
  [ -d "$HERE/terraform/.terraform" ] || $TF init -input=false
  $TF apply -auto-approve -target=aws_ecr_repository.app
  local repo
  repo=$($TF output -raw ecr_repository_url)
  aws ecr get-login-password | docker login --username AWS --password-stdin "${repo%%/*}"
  docker build --build-arg APP_VERSION=bootstrap -t "$repo:latest" "$HERE/../propertylite"
  docker push "$repo:latest"
  $TF apply -auto-approve
  aws ecs wait services-stable --cluster $CLUSTER --services $NAME-blue
  bash "$HERE/deploy.sh" status
}

down() {
  $TF destroy -auto-approve
}

# Simulate losing us-east-1a: a deny-all network ACL on that private subnet.
# Then do what the runbook says: move the service to the subnet that still works.
drill() {
  local live svc subnet_a subnet_b vpc assoc orig_acl drill_acl probe_log t0
  live=$(bash "$HERE/deploy.sh" status | awk '/live color/ {print $3}')
  svc=$NAME-$live
  read -r subnet_a subnet_b < <(aws ec2 describe-subnets \
    --filters "Name=tag:Name,Values=$NAME-vpc-private-*" \
    --query 'sort_by(Subnets,&AvailabilityZone)[].SubnetId' --output text)
  vpc=$(aws ec2 describe-subnets --subnet-ids "$subnet_a" --query 'Subnets[0].VpcId' --output text)
  read -r assoc orig_acl < <(aws ec2 describe-network-acls \
    --filters "Name=association.subnet-id,Values=$subnet_a" \
    --query "NetworkAcls[0].[Associations[?SubnetId=='$subnet_a'].NetworkAclAssociationId | [0], NetworkAclId]" --output text)

  log "live service $svc, tasks before:"
  tasks_by_az "$svc"

  probe_log=$(mktemp)
  python3 "$HERE/probe.py" "$(url)" 600 "$probe_log" &
  local probe_pid=$!
  sleep 20

  # A new network ACL has no allow rules, so it blocks everything.
  drill_acl=$(aws ec2 create-network-acl --vpc-id "$vpc" \
    --tag-specifications 'ResourceType=network-acl,Tags=[{Key=Name,Value=az-drill-deny-all}]' \
    --query 'NetworkAcl.NetworkAclId' --output text)
  t0=$(date +%s)
  assoc=$(aws ec2 replace-network-acl-association --association-id "$assoc" \
    --network-acl-id "$drill_acl" --query NewAssociationId --output text)
  log "T+0  us-east-1a private subnet cut off"

  wait_targets "$live" 1 "$t0"
  log "traffic is only going to the healthy AZ now"

  # Runbook step: run the service only in the surviving AZ.
  aws ecs update-service --cluster $CLUSTER --service "$svc" \
    --network-configuration "awsvpcConfiguration={subnets=[$subnet_b],securityGroups=[$(task_sg)],assignPublicIp=DISABLED}" >/dev/null
  log "T+$(( $(date +%s) - t0 ))s  service moved to $subnet_b only"
  aws ecs wait services-stable --cluster $CLUSTER --services "$svc"
  wait_targets "$live" 2 "$t0" exact
  log "T+$(( $(date +%s) - t0 ))s  back to 2 healthy tasks, all in us-east-1b"
  tasks_by_az "$svc"

  # Put things back the way they were.
  aws ec2 replace-network-acl-association --association-id "$assoc" --network-acl-id "$orig_acl" >/dev/null
  aws ec2 delete-network-acl --network-acl-id "$drill_acl"
  aws ecs update-service --cluster $CLUSTER --service "$svc" \
    --network-configuration "awsvpcConfiguration={subnets=[$subnet_a,$subnet_b],securityGroups=[$(task_sg)],assignPublicIp=DISABLED}" \
    --force-new-deployment >/dev/null
  log "restored the network ACL and both subnets"

  kill "$probe_pid" 2>/dev/null || true
  wait "$probe_pid" 2>/dev/null || true
  log "probe results:"
  cat "$probe_log"
}

task_sg() {
  aws ec2 describe-security-groups --filters Name=group-name,Values=$NAME-tasks-sg \
    --query 'SecurityGroups[0].GroupId' --output text
}

tasks_by_az() {
  local arns
  arns=$(aws ecs list-tasks --cluster $CLUSTER --service-name "$1" --query taskArns --output text)
  [ -n "$arns" ] && aws ecs describe-tasks --cluster $CLUSTER --tasks $arns \
    --query 'tasks[].[availabilityZone,lastStatus,healthStatus]' --output text
}

# wait_targets <color> <n> <t0> [exact]: wait until healthy targets == n and,
# with "exact", no other targets are left.
wait_targets() {
  local tg healthy total
  tg=$(aws elbv2 describe-target-groups --names "$NAME-$1" --query 'TargetGroups[0].TargetGroupArn' --output text)
  for _ in $(seq 120); do
    healthy=$(aws elbv2 describe-target-health --target-group-arn "$tg" \
      --query "length(TargetHealthDescriptions[?TargetHealth.State=='healthy'])" --output text)
    total=$(aws elbv2 describe-target-health --target-group-arn "$tg" \
      --query 'length(TargetHealthDescriptions)' --output text)
    log "T+$(( $(date +%s) - $3 ))s  healthy=$healthy total=$total"
    if [ "$healthy" -eq "$2" ] && { [ "${4:-}" != exact ] || [ "$total" -eq "$2" ]; }; then return 0; fi
    sleep 5
  done
  return 1
}

graphs() {
  mkdir -p "$HERE/screenshots"
  local dash
  dash=$(aws cloudwatch get-dashboard --dashboard-name $NAME-dashboard --query DashboardBody --output text)
  local i=0
  for title in cpu tasks alb-requests healthy-targets; do
    python3 -c '
import json, sys
w = json.loads(sys.argv[1])["widgets"][int(sys.argv[2])]["properties"]
w.pop("region", None)
w.update(width=900, height=350, start="-PT1H", timezone="-0600")
print(json.dumps(w))' "$dash" "$i" > /tmp/widget.json
    aws cloudwatch get-metric-widget-image --metric-widget file:///tmp/widget.json \
      --query MetricWidgetImage --output text | base64 -d > "$HERE/screenshots/$title.png"
    i=$((i + 1))
  done
  aws cloudwatch describe-alarms --alarm-name-prefix $NAME \
    --query 'MetricAlarms[].[AlarmName,StateValue,StateUpdatedTimestamp]' --output table
}

cost() {
  local filter='{"Not":{"Dimensions":{"Key":"RECORD_TYPE","Values":["Credit","Refund"]}}}'
  aws ce get-cost-and-usage \
    --time-period Start="$(date -u -d '-7 days' +%F)",End="$(date -u -d '+1 day' +%F)" \
    --granularity MONTHLY --metrics UnblendedCost --filter "$filter" \
    --group-by Type=DIMENSION,Key=SERVICE \
    --query 'ResultsByTime[].Groups[].[Metrics.UnblendedCost.Amount,Keys[0]]' --output text | sort -gr | head -8
}

case "${1:-}" in
  up) up ;;
  down) down ;;
  drill) drill ;;
  graphs) graphs ;;
  cost) cost ;;
  *) echo "usage: capstone.sh {up|drill|graphs|cost|down}" >&2; exit 2 ;;
esac
