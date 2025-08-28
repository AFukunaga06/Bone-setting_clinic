#!/bin/bash
set -euo pipefail

REGION="$1"

echo "===== $REGION のVPC一覧を取得 ====="
VPC_IDS=$(aws ec2 describe-vpcs --region "$REGION" --query "Vpcs[].VpcId" --output text)

for VPC_ID in $VPC_IDS; do
  echo "処理中: $VPC_ID"

  IS_DEFAULT=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --region "$REGION" --query "Vpcs[0].IsDefault" --output text)
  if [ "$IS_DEFAULT" == "true" ]; then
    echo "スキップ: デフォルトVPC"
    continue
  fi

  echo "→ サブネット削除"
  aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" --region "$REGION" --query "Subnets[].SubnetId" --output text | xargs -r -I{} aws ec2 delete-subnet --subnet-id {} --region "$REGION"

  echo "→ IGW削除"
  for IGW_ID in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values="$VPC_ID" --region "$REGION" --query "InternetGateways[].InternetGatewayId" --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID" --region "$REGION"
    aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID" --region "$REGION"
  done

  echo "→ ルートテーブル削除"
  aws ec2 describe-route-tables --filters Name=vpc-id,Values="$VPC_ID" --region "$REGION" \
    --query 'RouteTables[?Associations[?Main==`false`]].RouteTableId' --output text | \
    xargs -r -I{} aws ec2 delete-route-table --route-table-id {} --region "$REGION"

  echo "→ セキュリティグループ削除"
  aws ec2 describe-security-groups --filters Name=vpc-id,Values="$VPC_ID" --region "$REGION" \
    --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text | \
    xargs -r -I{} aws ec2 delete-security-group --group-id {} --region "$REGION"

  echo "→ DHCPオプション解除 & VPC削除"
  aws ec2 associate-dhcp-options --dhcp-options-id "default" --vpc-id "$VPC_ID" --region "$REGION"
  aws ec2 delete-vpc --vpc-id "$VPC_ID" --region "$REGION"
done

echo "===== DHCP Option Setの削除 ====="
DEFAULT_ID=$(aws ec2 describe-dhcp-options --region "$REGION" --filters Name=default,Values=true --query "DhcpOptions[0].DhcpOptionsId" --output text)
aws ec2 describe-dhcp-options --region "$REGION" --query "DhcpOptions[].DhcpOptionsId" --output text | grep -v "$DEFAULT_ID" | \
  xargs -r -I{} aws ec2 delete-dhcp-options --dhcp-options-id {} --region "$REGION"

echo "✅ $REGION 完了"
