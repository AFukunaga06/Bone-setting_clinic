#!/bin/bash

# ===========================================
# AWS Dify デプロイメント セキュリティ強化スクリプト
# ===========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
PROJECT_NAME="dify-secure"
AWS_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

log() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

success() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] SUCCESS: $1${NC}"
}

# Enable GuardDuty
enable_guardduty() {
    log "Enabling AWS GuardDuty..."
    
    if aws guardduty list-detectors --region $AWS_REGION --query 'DetectorIds[0]' --output text | grep -q "None"; then
        DETECTOR_ID=$(aws guardduty create-detector \
            --enable \
            --finding-publishing-frequency FIFTEEN_MINUTES \
            --query 'DetectorId' \
            --output text \
            --region $AWS_REGION)
        
        log "GuardDuty detector created: $DETECTOR_ID"
    else
        log "GuardDuty already enabled"
        DETECTOR_ID=$(aws guardduty list-detectors --region $AWS_REGION --query 'DetectorIds[0]' --output text)
    fi
    
    # Enable threat intelligence
    aws guardduty update-detector \
        --detector-id $DETECTOR_ID \
        --enable \
        --finding-publishing-frequency FIFTEEN_MINUTES \
        --region $AWS_REGION
    
    success "GuardDuty configuration completed"
}

# Setup CloudTrail
setup_cloudtrail() {
    log "Setting up AWS CloudTrail..."
    
    # Create S3 bucket for CloudTrail logs
    CLOUDTRAIL_BUCKET="${PROJECT_NAME}-cloudtrail-$(date +%s)"
    
    aws s3api create-bucket \
        --bucket $CLOUDTRAIL_BUCKET \
        --region $AWS_REGION \
        $(if [[ $AWS_REGION != "us-east-1" ]]; then echo "--create-bucket-configuration LocationConstraint=$AWS_REGION"; fi)
    
    # Create bucket policy for CloudTrail
    cat > /tmp/cloudtrail-policy.json << EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "AWSCloudTrailAclCheck",
            "Effect": "Allow",
            "Principal": {
                "Service": "cloudtrail.amazonaws.com"
            },
            "Action": "s3:GetBucketAcl",
            "Resource": "arn:aws:s3:::$CLOUDTRAIL_BUCKET"
        },
        {
            "Sid": "AWSCloudTrailWrite",
            "Effect": "Allow",
            "Principal": {
                "Service": "cloudtrail.amazonaws.com"
            },
            "Action": "s3:PutObject",
            "Resource": "arn:aws:s3:::$CLOUDTRAIL_BUCKET/*",
            "Condition": {
                "StringEquals": {
                    "s3:x-amz-acl": "bucket-owner-full-control"
                }
            }
        }
    ]
}
EOF
    
    aws s3api put-bucket-policy \
        --bucket $CLOUDTRAIL_BUCKET \
        --policy file:///tmp/cloudtrail-policy.json
    
    # Create CloudTrail
    aws cloudtrail create-trail \
        --name ${PROJECT_NAME}-trail \
        --s3-bucket-name $CLOUDTRAIL_BUCKET \
        --include-global-service-events \
        --is-multi-region-trail \
        --enable-log-file-validation \
        --region $AWS_REGION
    
    # Start logging
    aws cloudtrail start-logging \
        --name ${PROJECT_NAME}-trail \
        --region $AWS_REGION
    
    success "CloudTrail setup completed"
}

# Enable Config
enable_config() {
    log "Enabling AWS Config..."
    
    # Create Config service role
    cat > /tmp/config-trust-policy.json << EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "config.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
EOF
    
    aws iam create-role \
        --role-name ${PROJECT_NAME}-config-role \
        --assume-role-policy-document file:///tmp/config-trust-policy.json || true
    
    aws iam attach-role-policy \
        --role-name ${PROJECT_NAME}-config-role \
        --policy-arn arn:aws:iam::aws:policy/service-role/ConfigRole
    
    # Create S3 bucket for Config
    CONFIG_BUCKET="${PROJECT_NAME}-config-$(date +%s)"
    
    aws s3api create-bucket \
        --bucket $CONFIG_BUCKET \
        --region $AWS_REGION \
        $(if [[ $AWS_REGION != "us-east-1" ]]; then echo "--create-bucket-configuration LocationConstraint=$AWS_REGION"; fi)
    
    # Create Config delivery channel
    aws configservice put-delivery-channel \
        --delivery-channel name=${PROJECT_NAME}-delivery-channel,s3BucketName=$CONFIG_BUCKET \
        --region $AWS_REGION
    
    # Create Config configuration recorder
    ACCOUNT_ID=$(aws sts get-caller-identity --query 'Account' --output text)
    
    aws configservice put-configuration-recorder \
        --configuration-recorder name=${PROJECT_NAME}-recorder,roleARN=arn:aws:iam::${ACCOUNT_ID}:role/${PROJECT_NAME}-config-role,recordingGroup='{allSupported=true,includeGlobalResourceTypes=true}' \
        --region $AWS_REGION
    
    # Start Config recorder
    aws configservice start-configuration-recorder \
        --configuration-recorder-name ${PROJECT_NAME}-recorder \
        --region $AWS_REGION
    
    success "Config setup completed"
}

# Setup WAF
setup_waf() {
    log "Setting up AWS WAF..."
    
    # Create IP set for allowed admin IPs
    ADMIN_IP_SET_ID=$(aws wafv2 create-ip-set \
        --name ${PROJECT_NAME}-admin-ips \
        --scope REGIONAL \
        --ip-address-version IPV4 \
        --addresses "192.168.1.0/24" \
        --query 'Summary.Id' \
        --output text \
        --region $AWS_REGION)
    
    # Create WAF Web ACL
    cat > /tmp/waf-rules.json << EOF
{
    "Name": "${PROJECT_NAME}-waf",
    "Scope": "REGIONAL",
    "DefaultAction": {"Allow": {}},
    "Rules": [
        {
            "Name": "AWSManagedRulesCommonRuleSet",
            "Priority": 1,
            "OverrideAction": {"None": {}},
            "Statement": {
                "ManagedRuleGroupStatement": {
                    "VendorName": "AWS",
                    "Name": "AWSManagedRulesCommonRuleSet"
                }
            },
            "VisibilityConfig": {
                "SampledRequestsEnabled": true,
                "CloudWatchMetricsEnabled": true,
                "MetricName": "CommonRuleSetMetric"
            }
        },
        {
            "Name": "AWSManagedRulesKnownBadInputsRuleSet",
            "Priority": 2,
            "OverrideAction": {"None": {}},
            "Statement": {
                "ManagedRuleGroupStatement": {
                    "VendorName": "AWS",
                    "Name": "AWSManagedRulesKnownBadInputsRuleSet"
                }
            },
            "VisibilityConfig": {
                "SampledRequestsEnabled": true,
                "CloudWatchMetricsEnabled": true,
                "MetricName": "KnownBadInputsRuleSetMetric"
            }
        },
        {
            "Name": "AWSManagedRulesSQLiRuleSet",
            "Priority": 3,
            "OverrideAction": {"None": {}},
            "Statement": {
                "ManagedRuleGroupStatement": {
                    "VendorName": "AWS",
                    "Name": "AWSManagedRulesSQLiRuleSet"
                }
            },
            "VisibilityConfig": {
                "SampledRequestsEnabled": true,
                "CloudWatchMetricsEnabled": true,
                "MetricName": "SQLiRuleSetMetric"
            }
        },
        {
            "Name": "AdminIPRestriction",
            "Priority": 4,
            "Action": {"Block": {}},
            "Statement": {
                "AndStatement": {
                    "Statements": [
                        {
                            "ByteMatchStatement": {
                                "SearchString": "/admin",
                                "FieldToMatch": {"UriPath": {}},
                                "TextTransformations": [
                                    {
                                        "Priority": 1,
                                        "Type": "LOWERCASE"
                                    }
                                ],
                                "PositionalConstraint": "STARTS_WITH"
                            }
                        },
                        {
                            "NotStatement": {
                                "Statement": {
                                    "IPSetReferenceStatement": {
                                        "ARN": "arn:aws:wafv2:${AWS_REGION}:${ACCOUNT_ID}:regional/ipset/${PROJECT_NAME}-admin-ips/${ADMIN_IP_SET_ID}"
                                    }
                                }
                            }
                        }
                    ]
                }
            },
            "VisibilityConfig": {
                "SampledRequestsEnabled": true,
                "CloudWatchMetricsEnabled": true,
                "MetricName": "AdminIPRestrictionMetric"
            }
        },
        {
            "Name": "RateLimitRule",
            "Priority": 5,
            "Action": {"Block": {}},
            "Statement": {
                "RateBasedStatement": {
                    "Limit": 2000,
                    "AggregateKeyType": "IP"
                }
            },
            "VisibilityConfig": {
                "SampledRequestsEnabled": true,
                "CloudWatchMetricsEnabled": true,
                "MetricName": "RateLimitMetric"
            }
        }
    ],
    "VisibilityConfig": {
        "SampledRequestsEnabled": true,
        "CloudWatchMetricsEnabled": true,
        "MetricName": "DifyWAFMetric"
    }
}
EOF
    
    WAF_ARN=$(aws wafv2 create-web-acl \
        --cli-input-json file:///tmp/waf-rules.json \
        --query 'Summary.ARN' \
        --output text \
        --region $AWS_REGION)
    
    log "WAF Web ACL created: $WAF_ARN"
    
    # Update .env file
    sed -i "s|WAF_ACL_ID=.*|WAF_ACL_ID=$WAF_ARN|" .env.aws-secure
    
    success "WAF setup completed"
}

# Setup VPC Flow Logs
setup_vpc_flow_logs() {
    log "Setting up VPC Flow Logs..."
    
    # Get VPC ID from .env file
    VPC_ID=$(grep "VPC_ID=" .env.aws-secure | cut -d'=' -f2)
    
    if [[ -z "$VPC_ID" ]]; then
        warn "VPC_ID not found in .env file, skipping VPC Flow Logs"
        return
    fi
    
    # Create CloudWatch Log Group for VPC Flow Logs
    aws logs create-log-group \
        --log-group-name /aws/vpc/flowlogs \
        --region $AWS_REGION || true
    
    # Create IAM role for VPC Flow Logs
    cat > /tmp/vpc-flowlogs-trust-policy.json << EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "vpc-flow-logs.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
EOF
    
    aws iam create-role \
        --role-name ${PROJECT_NAME}-vpc-flowlogs-role \
        --assume-role-policy-document file:///tmp/vpc-flowlogs-trust-policy.json || true
    
    cat > /tmp/vpc-flowlogs-policy.json << EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "logs:CreateLogGroup",
                "logs:CreateLogStream",
                "logs:PutLogEvents",
                "logs:DescribeLogGroups",
                "logs:DescribeLogStreams"
            ],
            "Resource": "*"
        }
    ]
}
EOF
    
    aws iam put-role-policy \
        --role-name ${PROJECT_NAME}-vpc-flowlogs-role \
        --policy-name VPCFlowLogsPolicy \
        --policy-document file:///tmp/vpc-flowlogs-policy.json
    
    # Create VPC Flow Logs
    ACCOUNT_ID=$(aws sts get-caller-identity --query 'Account' --output text)
    
    aws ec2 create-flow-logs \
        --resource-type VPC \
        --resource-ids $VPC_ID \
        --traffic-type ALL \
        --log-destination-type cloud-watch-logs \
        --log-group-name /aws/vpc/flowlogs \
        --deliver-logs-permission-arn arn:aws:iam::${ACCOUNT_ID}:role/${PROJECT_NAME}-vpc-flowlogs-role \
        --region $AWS_REGION
    
    success "VPC Flow Logs setup completed"
}

# Setup SNS for security alerts
setup_security_alerts() {
    log "Setting up SNS for security alerts..."
    
    # Create SNS topic
    TOPIC_ARN=$(aws sns create-topic \
        --name ${PROJECT_NAME}-security-alerts \
        --query 'TopicArn' \
        --output text \
        --region $AWS_REGION)
    
    log "SNS topic created: $TOPIC_ARN"
    
    # Add email subscription if provided
    if [[ -n "${ALERT_EMAIL:-}" ]]; then
        aws sns subscribe \
            --topic-arn $TOPIC_ARN \
            --protocol email \
            --notification-endpoint $ALERT_EMAIL \
            --region $AWS_REGION
        
        log "Email subscription added: $ALERT_EMAIL"
    fi
    
    success "SNS security alerts setup completed"
}

# Create security monitoring alarms
create_security_alarms() {
    log "Creating security monitoring alarms..."
    
    TOPIC_ARN=$(aws sns list-topics --region $AWS_REGION --query "Topics[?ends_with(TopicArn, '${PROJECT_NAME}-security-alerts')].TopicArn" --output text)
    
    if [[ -z "$TOPIC_ARN" ]]; then
        warn "Security alerts SNS topic not found, skipping alarm creation"
        return
    fi
    
    # Root login alarm
    aws logs put-metric-filter \
        --log-group-name CloudTrail/LogGroup \
        --filter-name RootLogin \
        --filter-pattern '{ $.userIdentity.type = "Root" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != "AwsServiceEvent" }' \
        --metric-transformations \
            metricName=RootLoginCount,metricNamespace=SecurityMetrics,metricValue=1 \
        --region $AWS_REGION || true
    
    aws cloudwatch put-metric-alarm \
        --alarm-name "RootLoginAlarm" \
        --alarm-description "Alert when root user logs in" \
        --actions-enabled \
        --alarm-actions $TOPIC_ARN \
        --metric-name RootLoginCount \
        --namespace SecurityMetrics \
        --statistic Sum \
        --period 300 \
        --threshold 1 \
        --comparison-operator GreaterThanOrEqualToThreshold \
        --evaluation-periods 1 \
        --region $AWS_REGION
    
    # Failed login attempts
    aws logs put-metric-filter \
        --log-group-name /aws/ecs/dify \
        --filter-name FailedLogins \
        --filter-pattern '[timestamp, request_id, level="ERROR", msg="Failed login*"]' \
        --metric-transformations \
            metricName=FailedLoginCount,metricNamespace=SecurityMetrics,metricValue=1 \
        --region $AWS_REGION || true
    
    aws cloudwatch put-metric-alarm \
        --alarm-name "HighFailedLoginsAlarm" \
        --alarm-description "Alert on high failed login attempts" \
        --actions-enabled \
        --alarm-actions $TOPIC_ARN \
        --metric-name FailedLoginCount \
        --namespace SecurityMetrics \
        --statistic Sum \
        --period 300 \
        --threshold 10 \
        --comparison-operator GreaterThanThreshold \
        --evaluation-periods 2 \
        --region $AWS_REGION
    
    success "Security alarms created"
}

# Setup KMS encryption keys
setup_kms_keys() {
    log "Setting up KMS encryption keys..."
    
    # Create KMS key policy
    ACCOUNT_ID=$(aws sts get-caller-identity --query 'Account' --output text)
    
    cat > /tmp/kms-policy.json << EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "Enable IAM User Permissions",
            "Effect": "Allow",
            "Principal": {
                "AWS": "arn:aws:iam::${ACCOUNT_ID}:root"
            },
            "Action": "kms:*",
            "Resource": "*"
        },
        {
            "Sid": "Allow Dify services to use the key",
            "Effect": "Allow",
            "Principal": {
                "Service": [
                    "rds.amazonaws.com",
                    "s3.amazonaws.com",
                    "elasticache.amazonaws.com",
                    "logs.amazonaws.com"
                ]
            },
            "Action": [
                "kms:Encrypt",
                "kms:Decrypt",
                "kms:ReEncrypt*",
                "kms:GenerateDataKey*",
                "kms:DescribeKey"
            ],
            "Resource": "*"
        }
    ]
}
EOF
    
    # Create KMS key
    KMS_KEY_ID=$(aws kms create-key \
        --description "Dify encryption key" \
        --policy file:///tmp/kms-policy.json \
        --query 'KeyMetadata.KeyId' \
        --output text \
        --region $AWS_REGION)
    
    # Create key alias
    aws kms create-alias \
        --alias-name alias/${PROJECT_NAME}-encryption-key \
        --target-key-id $KMS_KEY_ID \
        --region $AWS_REGION
    
    # Get key ARN
    KMS_KEY_ARN=$(aws kms describe-key \
        --key-id $KMS_KEY_ID \
        --query 'KeyMetadata.Arn' \
        --output text \
        --region $AWS_REGION)
    
    # Update .env file
    sed -i "s|KMS_KEY_ID=.*|KMS_KEY_ID=$KMS_KEY_ARN|" .env.aws-secure
    
    success "KMS encryption keys setup completed"
}

# Cleanup temporary files
cleanup() {
    log "Cleaning up temporary files..."
    rm -f /tmp/cloudtrail-policy.json
    rm -f /tmp/config-trust-policy.json
    rm -f /tmp/waf-rules.json
    rm -f /tmp/vpc-flowlogs-trust-policy.json
    rm -f /tmp/vpc-flowlogs-policy.json
    rm -f /tmp/kms-policy.json
}

# Main execution
main() {
    log "Starting AWS security hardening for Dify deployment..."
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --region)
                AWS_REGION="$2"
                shift 2
                ;;
            --alert-email)
                ALERT_EMAIL="$2"
                shift 2
                ;;
            --skip-guardduty)
                SKIP_GUARDDUTY="true"
                shift
                ;;
            --skip-waf)
                SKIP_WAF="true"
                shift
                ;;
            --help)
                echo "Usage: $0 [OPTIONS]"
                echo "Options:"
                echo "  --region REGION       AWS region (default: us-east-1)"
                echo "  --alert-email EMAIL   Email for security alerts"
                echo "  --skip-guardduty      Skip GuardDuty setup"
                echo "  --skip-waf            Skip WAF setup"
                echo "  --help                Show this help"
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                ;;
        esac
    done
    
    # Load environment variables if .env file exists
    if [[ -f ".env.aws-secure" ]]; then
        source .env.aws-secure
    fi
    
    # Execute security hardening steps
    if [[ "${SKIP_GUARDDUTY:-false}" != "true" ]]; then
        enable_guardduty
    fi
    
    setup_cloudtrail
    enable_config
    
    if [[ "${SKIP_WAF:-false}" != "true" ]]; then
        setup_waf
    fi
    
    setup_vpc_flow_logs
    setup_security_alerts
    create_security_alarms
    setup_kms_keys
    
    cleanup
    
    success "AWS security hardening completed!"
    
    log "Security features enabled:"
    log "✓ GuardDuty threat detection"
    log "✓ CloudTrail API logging"
    log "✓ Config compliance monitoring"
    log "✓ WAF web application firewall"
    log "✓ VPC Flow Logs"
    log "✓ SNS security alerts"
    log "✓ CloudWatch security alarms"
    log "✓ KMS encryption keys"
    
    warn "Next steps:"
    warn "1. Confirm email subscription for security alerts"
    warn "2. Review and customize WAF rules as needed"
    warn "3. Configure GuardDuty findings export"
    warn "4. Set up AWS Security Hub for centralized security findings"
}

# Trap cleanup function
trap cleanup EXIT

# Execute main function
main "$@"