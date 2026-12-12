#!/usr/bin/env bash
# Blue/green deploy for PropertyLite. GitHub Actions runs this on every push to
# main, and I can run it by hand from WSL.
#
#   bash week-12/deploy.sh deploy <image-uri>   new image -> idle color -> cutover
#   bash week-12/deploy.sh rollback             move traffic back to the other color
#   bash week-12/deploy.sh status               which color is live, and target health
set -euo pipefail

REGION=${AWS_REGION:-us-east-1}
NAME=propertylite
CLUSTER=$NAME-cluster
DESIRED=${DESIRED_COUNT:-2}
export AWS_DEFAULT_REGION=$REGION

log() { echo "[$(date +%H:%M:%S)] $*"; }

lb_arn() { aws elbv2 describe-load-balancers --names $NAME-alb --query 'LoadBalancers[0].LoadBalancerArn' --output text; }
lb_dns() { aws elbv2 describe-load-balancers --names $NAME-alb --query 'LoadBalancers[0].DNSName' --output text; }
tg_arn() { aws elbv2 describe-target-groups --names "$NAME-$1" --query 'TargetGroups[0].TargetGroupArn' --output text; }
listener_arn() { aws elbv2 describe-listeners --load-balancer-arn "$(lb_arn)" --query 'Listeners[?Port==`80`].ListenerArn' --output text; }

live_color() {
  local tg
  tg=$(aws elbv2 describe-listeners --listener-arns "$(listener_arn)" \
    --query 'Listeners[0].DefaultActions[0].TargetGroupArn' --output text)
  [[ $tg == *"/$NAME-blue/"* ]] && echo blue || echo green
}
other() { [[ $1 == blue ]] && echo green || echo blue; }

scale() {
  aws ecs update-service --cluster $CLUSTER --service "$NAME-$1" --desired-count "$2" >/dev/null
}

# Wait until the color's target group has $DESIRED healthy targets and nothing else.
wait_healthy() {
  local tg states
  tg=$(tg_arn "$1")
  for _ in $(seq 60); do
    states=$(aws elbv2 describe-target-health --target-group-arn "$tg" \
      --query 'TargetHealthDescriptions[].TargetHealth.State' --output text)
    log "$1 targets: ${states:-none}"
    if [[ $(wc -w <<<"$states") -eq $DESIRED && $(tr ' \t' '\n\n' <<<"$states" | grep -vc '^healthy$') -eq 0 ]]; then
      return 0
    fi
    sleep 10
  done
  return 1
}

# Call the color directly through the ALB with the test header.
smoke_test() {
  local url="http://$(lb_dns)" body
  body=$(curl -fsS -H "X-Deploy-Color: $1" "$url/health") || return 1
  log "health: $body"
  grep -Eq "\"color\": ?\"$1\"" <<<"$body" || return 1
  curl -fsS -o /dev/null -H "X-Deploy-Color: $1" "$url/properties/R100234" || return 1
  log "smoke test passed for $1"
}

cutover() {
  aws elbv2 modify-listener --listener-arn "$(listener_arn)" \
    --default-actions "Type=forward,TargetGroupArn=$(tg_arn "$1")" >/dev/null
  log "listener now forwards to $1"
}

# Start $1 with whatever task definition its service has, check it, then move
# traffic to it and scale the old color down. If a check fails, live traffic
# never moved, so stopping the new color is the whole rollback.
promote() {
  local new=$1 old
  old=$(other "$new")
  scale "$new" "$DESIRED"
  log "waiting for $NAME-$new to be stable"
  if ! aws ecs wait services-stable --cluster $CLUSTER --services "$NAME-$new" ||
     ! wait_healthy "$new" || ! smoke_test "$new"; then
    log "$new failed its checks, scaling it to 0. $old is still live."
    scale "$new" 0
    return 1
  fi
  cutover "$new"
  sleep 20 # let in-flight requests to the old color finish
  scale "$old" 0
  log "done: $new is live"
}

deploy() {
  local image=${1:?usage: deploy.sh deploy <image-uri>} live idle td td_json new_td
  live=$(live_color)
  idle=$(other "$live")
  log "live is $live, deploying $image to $idle"

  td=$(aws ecs describe-services --cluster $CLUSTER --services "$NAME-$idle" \
    --query 'services[0].taskDefinition' --output text)
  # Copy the idle color's task definition and only change the image.
  # (AWS CLI v2 can't read --cli-input-json from a pipe, so it goes in a variable.)
  td_json=$(aws ecs describe-task-definition --task-definition "$td" --query taskDefinition |
    IMAGE="$image" python3 -c '
import json, os, sys
td = json.load(sys.stdin)
td["containerDefinitions"][0]["image"] = os.environ["IMAGE"]
keep = ["family", "taskRoleArn", "executionRoleArn", "networkMode",
        "containerDefinitions", "requiresCompatibilities", "cpu", "memory"]
print(json.dumps({k: td[k] for k in keep}))')
  new_td=$(aws ecs register-task-definition --cli-input-json "$td_json" \
    --query 'taskDefinition.taskDefinitionArn' --output text)
  log "registered $new_td"

  aws ecs update-service --cluster $CLUSTER --service "$NAME-$idle" --task-definition "$new_td" >/dev/null
  promote "$idle"
}

rollback() {
  local live prev
  live=$(live_color)
  prev=$(other "$live")
  log "rolling back from $live to $prev (its last task definition)"
  promote "$prev"
}

status() {
  local live
  live=$(live_color)
  echo "live color: $live"
  local c tasks
  for c in blue green; do
    aws ecs describe-services --cluster $CLUSTER --services "$NAME-$c" \
      --query 'services[0].[serviceName,taskDefinition,desiredCount,runningCount]' --output text
    tasks=$(aws ecs list-tasks --cluster $CLUSTER --service-name "$NAME-$c" --query taskArns --output text)
    [ -n "$tasks" ] && aws ecs describe-tasks --cluster $CLUSTER --tasks $tasks \
      --query 'tasks[].[availabilityZone,containers[0].networkInterfaces[0].privateIpv4Address,lastStatus]' --output text
    aws elbv2 describe-target-health --target-group-arn "$(tg_arn $c)" \
      --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
  done
  curl -s "http://$(lb_dns)/health"; echo
}

case "${1:-}" in
  deploy) shift; deploy "$@" ;;
  rollback) rollback ;;
  status) status ;;
  *) echo "usage: deploy.sh {deploy <image-uri>|rollback|status}" >&2; exit 2 ;;
esac
