#!/usr/bin/env bash
# Week 11 lab: CloudWatch dashboard, SNS alert, CPU alarm, and cost check.
# Run from WSL at the repo root: bash week-11/lab.sh <step>
set -euo pipefail

REGION=us-east-1
CLUSTER=training-cluster
SERVICE=property-api-service
REPO=property-api
DASHBOARD=training-dashboard
TOPIC=training-alerts
ALARM=high-cpu-property-api
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"
TOPIC_ARN="arn:aws:sns:$REGION:$ACCOUNT:$TOPIC"

my_ip() { echo "$(curl -s https://checkip.amazonaws.com)/32"; }

task_ip() {
  local task eni
  task=$(aws ecs list-tasks --region $REGION --cluster $CLUSTER --service-name $SERVICE --query 'taskArns[0]' --output text)
  eni=$(aws ecs describe-tasks --region $REGION --cluster $CLUSTER --tasks "$task" \
    --query "tasks[0].attachments[0].details[?name=='networkInterfaceId'].value" --output text)
  aws ec2 describe-network-interfaces --region $REGION --network-interface-ids "$eni" \
    --query 'NetworkInterfaces[0].Association.PublicIp' --output text
}

# Bring back the Week 9 service: ECR repo, image, and the Terraform stack.
deploy() {
  aws ecr describe-repositories --region $REGION --repository-names $REPO >/dev/null 2>&1 ||
    aws ecr create-repository --region $REGION --repository-name $REPO >/dev/null
  aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin "$REGISTRY"
  docker build -t "$REGISTRY/$REPO:latest" "$ROOT/propertylite"
  docker push "$REGISTRY/$REPO:latest"
  [ -d "$ROOT/week-09/.terraform" ] || terraform -chdir="$ROOT/week-09" init -input=false
  terraform -chdir="$ROOT/week-09" apply -auto-approve -var="my_ip_cidr=$(my_ip)"
  # Container Insights is off by default (Debug Lab 11.3). It only covers tasks
  # started after it is turned on, so start a fresh task afterwards.
  aws ecs update-cluster-settings --region $REGION --cluster $CLUSTER \
    --settings name=containerInsights,value=enabled >/dev/null
  aws ecs update-service --region $REGION --cluster $CLUSTER --service $SERVICE --force-new-deployment >/dev/null
  aws ecs wait services-stable --region $REGION --cluster $CLUSTER --services $SERVICE
  echo "Task IP: $(task_ip)"
}

# Lab 11.1: dashboard, SNS topic and email subscription, CPU alarm.
monitor() {
  : "${ALERT_EMAIL:?Set ALERT_EMAIL to the address that should get alarm emails}"
  aws cloudwatch put-dashboard --region $REGION --dashboard-name $DASHBOARD \
    --dashboard-body "file://$HERE/dashboard.json"
  aws sns create-topic --region $REGION --name $TOPIC >/dev/null
  aws sns subscribe --region $REGION --topic-arn "$TOPIC_ARN" --protocol email \
    --notification-endpoint "$ALERT_EMAIL" >/dev/null
  echo "Confirm the subscription email before running the load test."
  aws cloudwatch put-metric-alarm --region $REGION \
    --alarm-name $ALARM \
    --namespace AWS/ECS \
    --metric-name CPUUtilization \
    --dimensions Name=ServiceName,Value=$SERVICE Name=ClusterName,Value=$CLUSTER \
    --statistic Average --period 60 --evaluation-periods 2 --threshold 70 \
    --comparison-operator GreaterThanThreshold \
    --alarm-actions "$TOPIC_ARN"
}

status() {
  aws cloudwatch describe-alarms --region $REGION --alarm-names $ALARM \
    --query 'MetricAlarms[0].[AlarmName,StateValue,StateReason]' --output text
  aws sns list-subscriptions-by-topic --region $REGION --topic-arn "$TOPIC_ARN" \
    --query 'Subscriptions[].SubscriptionArn' --output text
  aws cloudwatch get-metric-statistics --region $REGION --namespace AWS/ECS --metric-name CPUUtilization \
    --dimensions Name=ServiceName,Value=$SERVICE Name=ClusterName,Value=$CLUSTER \
    --start-time "$(date -u -d '-20 min' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" \
    --period 60 --statistics Average --query 'sort_by(Datapoints,&Timestamp)[].[Timestamp,Average]' --output text
}

# Push the 0.25 vCPU task over 70% CPU with HTTP requests.
load() {
  python3 "$HERE/load.py" "http://$(task_ip):8080" "${1:-600}" "${2:-64}"
}

# Lab 11.2: cost by service for the last 7 days, credits left out.
cost() {
  local filter='{"Not":{"Dimensions":{"Key":"RECORD_TYPE","Values":["Credit","Refund"]}}}'
  aws ce get-cost-and-usage \
    --time-period Start="$(date -u -d '-7 days' +%F)",End="$(date -u +%F)" \
    --granularity MONTHLY --metrics UnblendedCost --filter "$filter" \
    --group-by Type=DIMENSION,Key=SERVICE \
    --query 'ResultsByTime[0].Groups[].[Metrics.UnblendedCost.Amount,Keys[0]]' --output text | sort -gr | head -5
}

cleanup() {
  aws cloudwatch delete-alarms --region $REGION --alarm-names $ALARM || true
  aws cloudwatch delete-dashboards --region $REGION --dashboard-names $DASHBOARD || true
  aws sns delete-topic --region $REGION --topic-arn "$TOPIC_ARN" || true
  # If WSL DNS breaks Terraform, see the Cleanup note in week-11/README.md.
  terraform -chdir="$ROOT/week-09" destroy -auto-approve -var="my_ip_cidr=$(my_ip)" ||
    echo "terraform destroy failed, run it again before you stop" >&2
  aws ecr delete-repository --region $REGION --repository-name $REPO --force >/dev/null || true
  aws logs delete-log-group --region $REGION --log-group-name /aws/ecs/containerinsights/$CLUSTER/performance 2>/dev/null || true
}

case "${1:-}" in
  deploy) deploy ;;
  monitor) monitor ;;
  status) status ;;
  load) shift; load "$@" ;;
  cost) cost ;;
  cleanup) cleanup ;;
  *) echo "Usage: bash week-11/lab.sh {deploy|monitor|status|load [seconds] [threads]|cost|cleanup}" >&2; exit 2 ;;
esac
