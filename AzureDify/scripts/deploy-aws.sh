#!/bin/bash

# ===========================================
# Dify AWS セキュア自動デプロイメントスクリプト
# ===========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
PROJECT_NAME="dify-secure"
AWS_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
DOMAIN_NAME="${DOMAIN_NAME:-}"
ENABLE_ALB="${ENABLE_ALB:-true}"
ENABLE_ECS="${ENABLE_ECS:-false}"
SSL_METHOD="${SSL_METHOD:-acm}" # acm or letsencrypt

# Logging function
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

# Check prerequisites
check_prerequisites() {
    log "Checking prerequisites..."
    
    # Check if running as root
    if [[ $EUID -eq 0 ]]; then
        error "This script should not be run as root for security reasons"
    fi
    
    # Check AWS CLI
    if ! command -v aws &> /dev/null; then
        error "AWS CLI is not installed. Please install it first."
    fi
    
    # Check Docker
    if ! command -v docker &> /dev/null; then
        error "Docker is not installed. Please install it first."
    fi
    
    # Check Docker Compose
    if ! command -v docker-compose &> /dev/null; then
        error "Docker Compose is not installed. Please install it first."
    fi
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        error "AWS credentials are not configured properly"
    fi
    
    # Check if .env file exists
    if [[ ! -f ".env.aws-secure" ]]; then
        warn ".env.aws-secure not found. Creating from template..."
        cp config/.env.aws-secure .env.aws-secure
    fi
    
    success "Prerequisites check completed"
}

# Create VPC and networking
setup_networking() {
    log "Setting up VPC and networking..."
    
    # Create VPC
    VPC_ID=$(aws ec2 create-vpc \
        --cidr-block 10.0.0.0/16 \
        --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT_NAME}-vpc}]" \
        --query 'Vpc.VpcId' \
        --output text \
        --region $AWS_REGION)
    
    log "Created VPC: $VPC_ID"
    
    # Enable DNS hostnames
    aws ec2 modify-vpc-attribute \
        --vpc-id $VPC_ID \
        --enable-dns-hostnames \
        --region $AWS_REGION
    
    # Create Internet Gateway
    IGW_ID=$(aws ec2 create-internet-gateway \
        --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT_NAME}-igw}]" \
        --query 'InternetGateway.InternetGatewayId' \
        --output text \
        --region $AWS_REGION)
    
    aws ec2 attach-internet-gateway \
        --vpc-id $VPC_ID \
        --internet-gateway-id $IGW_ID \
        --region $AWS_REGION
    
    # Create Public Subnets
    SUBNET_1_ID=$(aws ec2 create-subnet \
        --vpc-id $VPC_ID \
        --cidr-block 10.0.1.0/24 \
        --availability-zone ${AWS_REGION}a \
        --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-subnet-1}]" \
        --query 'Subnet.SubnetId' \
        --output text \
        --region $AWS_REGION)
    
    SUBNET_2_ID=$(aws ec2 create-subnet \
        --vpc-id $VPC_ID \
        --cidr-block 10.0.2.0/24 \
        --availability-zone ${AWS_REGION}b \
        --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-subnet-2}]" \
        --query 'Subnet.SubnetId' \
        --output text \
        --region $AWS_REGION)
    
    # Create Private Subnets
    PRIVATE_SUBNET_1_ID=$(aws ec2 create-subnet \
        --vpc-id $VPC_ID \
        --cidr-block 10.0.10.0/24 \
        --availability-zone ${AWS_REGION}a \
        --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-subnet-1}]" \
        --query 'Subnet.SubnetId' \
        --output text \
        --region $AWS_REGION)
    
    PRIVATE_SUBNET_2_ID=$(aws ec2 create-subnet \
        --vpc-id $VPC_ID \
        --cidr-block 10.0.11.0/24 \
        --availability-zone ${AWS_REGION}b \
        --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-subnet-2}]" \
        --query 'Subnet.SubnetId' \
        --output text \
        --region $AWS_REGION)
    
    # Create Route Table
    ROUTE_TABLE_ID=$(aws ec2 create-route-table \
        --vpc-id $VPC_ID \
        --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-rt}]" \
        --query 'RouteTable.RouteTableId' \
        --output text \
        --region $AWS_REGION)
    
    # Add route to Internet Gateway
    aws ec2 create-route \
        --route-table-id $ROUTE_TABLE_ID \
        --destination-cidr-block 0.0.0.0/0 \
        --gateway-id $IGW_ID \
        --region $AWS_REGION
    
    # Associate subnets with route table
    aws ec2 associate-route-table \
        --subnet-id $SUBNET_1_ID \
        --route-table-id $ROUTE_TABLE_ID \
        --region $AWS_REGION
    
    aws ec2 associate-route-table \
        --subnet-id $SUBNET_2_ID \
        --route-table-id $ROUTE_TABLE_ID \
        --region $AWS_REGION
    
    # Update .env file with network info
    sed -i "s/VPC_ID=.*/VPC_ID=$VPC_ID/" .env.aws-secure
    sed -i "s/SUBNET_IDS=.*/SUBNET_IDS=$SUBNET_1_ID,$SUBNET_2_ID/" .env.aws-secure
    
    success "Networking setup completed"
}

# Create security groups
create_security_groups() {
    log "Creating security groups..."
    
    # ALB Security Group
    ALB_SG_ID=$(aws ec2 create-security-group \
        --group-name ${PROJECT_NAME}-alb-sg \
        --description "Security group for Application Load Balancer" \
        --vpc-id $VPC_ID \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=${PROJECT_NAME}-alb-sg}]" \
        --query 'GroupId' \
        --output text \
        --region $AWS_REGION)
    
    # Allow HTTP and HTTPS to ALB
    aws ec2 authorize-security-group-ingress \
        --group-id $ALB_SG_ID \
        --protocol tcp \
        --port 80 \
        --cidr 0.0.0.0/0 \
        --region $AWS_REGION
    
    aws ec2 authorize-security-group-ingress \
        --group-id $ALB_SG_ID \
        --protocol tcp \
        --port 443 \
        --cidr 0.0.0.0/0 \
        --region $AWS_REGION
    
    # ECS/EC2 Security Group
    APP_SG_ID=$(aws ec2 create-security-group \
        --group-name ${PROJECT_NAME}-app-sg \
        --description "Security group for Dify application" \
        --vpc-id $VPC_ID \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=${PROJECT_NAME}-app-sg}]" \
        --query 'GroupId' \
        --output text \
        --region $AWS_REGION)
    
    # Allow traffic from ALB to application
    aws ec2 authorize-security-group-ingress \
        --group-id $APP_SG_ID \
        --protocol tcp \
        --port 80 \
        --source-group $ALB_SG_ID \
        --region $AWS_REGION
    
    aws ec2 authorize-security-group-ingress \
        --group-id $APP_SG_ID \
        --protocol tcp \
        --port 443 \
        --source-group $ALB_SG_ID \
        --region $AWS_REGION
    
    # Database Security Group
    DB_SG_ID=$(aws ec2 create-security-group \
        --group-name ${PROJECT_NAME}-db-sg \
        --description "Security group for database" \
        --vpc-id $VPC_ID \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=${PROJECT_NAME}-db-sg}]" \
        --query 'GroupId' \
        --output text \
        --region $AWS_REGION)
    
    # Allow database access from application
    aws ec2 authorize-security-group-ingress \
        --group-id $DB_SG_ID \
        --protocol tcp \
        --port 5432 \
        --source-group $APP_SG_ID \
        --region $AWS_REGION
    
    aws ec2 authorize-security-group-ingress \
        --group-id $DB_SG_ID \
        --protocol tcp \
        --port 6379 \
        --source-group $APP_SG_ID \
        --region $AWS_REGION
    
    # Update .env file
    sed -i "s/SECURITY_GROUP_ID=.*/SECURITY_GROUP_ID=$APP_SG_ID/" .env.aws-secure
    
    success "Security groups created"
}

# Setup RDS PostgreSQL
setup_database() {
    log "Setting up RDS PostgreSQL..."
    
    # Create DB subnet group
    aws rds create-db-subnet-group \
        --db-subnet-group-name ${PROJECT_NAME}-db-subnet-group \
        --db-subnet-group-description "Subnet group for Dify database" \
        --subnet-ids $PRIVATE_SUBNET_1_ID $PRIVATE_SUBNET_2_ID \
        --tags Key=Name,Value=${PROJECT_NAME}-db-subnet-group \
        --region $AWS_REGION
    
    # Generate random password
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
    
    # Create RDS instance
    aws rds create-db-instance \
        --db-instance-identifier ${PROJECT_NAME}-db \
        --db-instance-class db.t3.micro \
        --engine postgres \
        --engine-version 15.4 \
        --master-username dify_admin \
        --master-user-password "$DB_PASSWORD" \
        --allocated-storage 20 \
        --vpc-security-group-ids $DB_SG_ID \
        --db-subnet-group-name ${PROJECT_NAME}-db-subnet-group \
        --backup-retention-period 7 \
        --storage-encrypted \
        --deletion-protection \
        --enable-performance-insights \
        --monitoring-interval 60 \
        --tags Key=Name,Value=${PROJECT_NAME}-database \
        --region $AWS_REGION
    
    log "Waiting for database to be available..."
    aws rds wait db-instance-available \
        --db-instance-identifier ${PROJECT_NAME}-db \
        --region $AWS_REGION
    
    # Get database endpoint
    DB_HOST=$(aws rds describe-db-instances \
        --db-instance-identifier ${PROJECT_NAME}-db \
        --query 'DBInstances[0].Endpoint.Address' \
        --output text \
        --region $AWS_REGION)
    
    # Update .env file
    sed -i "s/DB_HOST=.*/DB_HOST=$DB_HOST/" .env.aws-secure
    sed -i "s/DB_PASSWORD=.*/DB_PASSWORD=$DB_PASSWORD/" .env.aws-secure
    
    success "Database setup completed"
}

# Setup ElastiCache Redis
setup_redis() {
    log "Setting up ElastiCache Redis..."
    
    # Create cache subnet group
    aws elasticache create-cache-subnet-group \
        --cache-subnet-group-name ${PROJECT_NAME}-redis-subnet-group \
        --cache-subnet-group-description "Subnet group for Dify Redis" \
        --subnet-ids $PRIVATE_SUBNET_1_ID $PRIVATE_SUBNET_2_ID \
        --region $AWS_REGION
    
    # Generate Redis password
    REDIS_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
    
    # Create Redis cluster
    aws elasticache create-cache-cluster \
        --cache-cluster-id ${PROJECT_NAME}-redis \
        --cache-node-type cache.t3.micro \
        --engine redis \
        --engine-version 7.0 \
        --num-cache-nodes 1 \
        --cache-parameter-group-name default.redis7 \
        --cache-subnet-group-name ${PROJECT_NAME}-redis-subnet-group \
        --security-group-ids $DB_SG_ID \
        --auth-token "$REDIS_PASSWORD" \
        --transit-encryption-enabled \
        --at-rest-encryption-enabled \
        --tags Key=Name,Value=${PROJECT_NAME}-redis \
        --region $AWS_REGION
    
    log "Waiting for Redis cluster to be available..."
    aws elasticache wait cache-cluster-available \
        --cache-cluster-id ${PROJECT_NAME}-redis \
        --region $AWS_REGION
    
    # Get Redis endpoint
    REDIS_HOST=$(aws elasticache describe-cache-clusters \
        --cache-cluster-id ${PROJECT_NAME}-redis \
        --show-cache-node-info \
        --query 'CacheClusters[0].CacheNodes[0].Endpoint.Address' \
        --output text \
        --region $AWS_REGION)
    
    # Update .env file
    sed -i "s/REDIS_HOST=.*/REDIS_HOST=$REDIS_HOST/" .env.aws-secure
    sed -i "s/REDIS_PASSWORD=.*/REDIS_PASSWORD=$REDIS_PASSWORD/" .env.aws-secure
    
    success "Redis setup completed"
}

# Setup S3 bucket
setup_storage() {
    log "Setting up S3 storage..."
    
    # Generate unique bucket name
    BUCKET_NAME="${PROJECT_NAME}-files-$(date +%s)"
    
    # Create S3 bucket
    aws s3api create-bucket \
        --bucket $BUCKET_NAME \
        --region $AWS_REGION \
        $(if [[ $AWS_REGION != "us-east-1" ]]; then echo "--create-bucket-configuration LocationConstraint=$AWS_REGION"; fi)
    
    # Enable versioning
    aws s3api put-bucket-versioning \
        --bucket $BUCKET_NAME \
        --versioning-configuration Status=Enabled \
        --region $AWS_REGION
    
    # Enable encryption
    aws s3api put-bucket-encryption \
        --bucket $BUCKET_NAME \
        --server-side-encryption-configuration '{
            "Rules": [{
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }]
        }' \
        --region $AWS_REGION
    
    # Block public access
    aws s3api put-public-access-block \
        --bucket $BUCKET_NAME \
        --public-access-block-configuration \
            "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
        --region $AWS_REGION
    
    # Update .env file
    sed -i "s/S3_BUCKET_NAME=.*/S3_BUCKET_NAME=$BUCKET_NAME/" .env.aws-secure
    
    success "S3 storage setup completed"
}

# Create SSL certificate
setup_ssl() {
    log "Setting up SSL certificate..."
    
    if [[ "$SSL_METHOD" == "acm" && -n "$DOMAIN_NAME" ]]; then
        # Request certificate from ACM
        CERT_ARN=$(aws acm request-certificate \
            --domain-name $DOMAIN_NAME \
            --subject-alternative-names "*.${DOMAIN_NAME}" \
            --validation-method DNS \
            --query 'CertificateArn' \
            --output text \
            --region $AWS_REGION)
        
        log "Certificate requested: $CERT_ARN"
        log "Please validate the certificate using DNS validation before proceeding"
        
        # Update .env file
        sed -i "s|ACM_CERTIFICATE_ARN=.*|ACM_CERTIFICATE_ARN=$CERT_ARN|" .env.aws-secure
        
    else
        warn "Using self-signed certificates or Let's Encrypt setup will be configured later"
    fi
}

# Setup Application Load Balancer
setup_alb() {
    if [[ "$ENABLE_ALB" != "true" ]]; then
        log "Skipping ALB setup"
        return
    fi
    
    log "Setting up Application Load Balancer..."
    
    # Create ALB
    ALB_ARN=$(aws elbv2 create-load-balancer \
        --name ${PROJECT_NAME}-alb \
        --subnets $SUBNET_1_ID $SUBNET_2_ID \
        --security-groups $ALB_SG_ID \
        --scheme internet-facing \
        --type application \
        --ip-address-type ipv4 \
        --tags Key=Name,Value=${PROJECT_NAME}-alb \
        --query 'LoadBalancers[0].LoadBalancerArn' \
        --output text \
        --region $AWS_REGION)
    
    # Get ALB DNS name
    ALB_DNS=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns $ALB_ARN \
        --query 'LoadBalancers[0].DNSName' \
        --output text \
        --region $AWS_REGION)
    
    # Create target group
    TARGET_GROUP_ARN=$(aws elbv2 create-target-group \
        --name ${PROJECT_NAME}-targets \
        --protocol HTTP \
        --port 80 \
        --vpc-id $VPC_ID \
        --health-check-protocol HTTP \
        --health-check-path /health \
        --health-check-interval-seconds 30 \
        --health-check-timeout-seconds 10 \
        --healthy-threshold-count 2 \
        --unhealthy-threshold-count 3 \
        --query 'TargetGroups[0].TargetGroupArn' \
        --output text \
        --region $AWS_REGION)
    
    # Create HTTP listener (redirect to HTTPS)
    aws elbv2 create-listener \
        --load-balancer-arn $ALB_ARN \
        --protocol HTTP \
        --port 80 \
        --default-actions Type=redirect,RedirectConfig="{Protocol=HTTPS,Port=443,StatusCode=HTTP_301}" \
        --region $AWS_REGION
    
    # Create HTTPS listener (if certificate is available)
    if [[ -n "${ACM_CERTIFICATE_ARN:-}" ]]; then
        aws elbv2 create-listener \
            --load-balancer-arn $ALB_ARN \
            --protocol HTTPS \
            --port 443 \
            --certificates CertificateArn=$ACM_CERTIFICATE_ARN \
            --default-actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN \
            --region $AWS_REGION
    fi
    
    # Update .env file
    sed -i "s/ALB_DOMAIN_NAME=.*/ALB_DOMAIN_NAME=$ALB_DNS/" .env.aws-secure
    sed -i "s|ALB_TARGET_GROUP_ARN=.*|ALB_TARGET_GROUP_ARN=$TARGET_GROUP_ARN|" .env.aws-secure
    
    success "ALB setup completed"
}

# Create directories and prepare files
prepare_deployment() {
    log "Preparing deployment files..."
    
    # Create necessary directories
    mkdir -p volumes/{postgres/data,redis/data,weaviate/data,app/storage,sandbox/dependencies}
    mkdir -p logs/{nginx,dify}
    mkdir -p ssl/{nginx,postgres,redis}
    mkdir -p cloudwatch
    mkdir -p fluent-bit
    
    # Set proper permissions
    chmod 700 ssl
    chmod 755 volumes logs
    
    # Create CloudWatch agent configuration
    cat > cloudwatch/amazon-cloudwatch-agent.json << EOF
{
    "logs": {
        "logs_collected": {
            "files": {
                "collect_list": [
                    {
                        "file_path": "/var/log/dify/dify.log",
                        "log_group_name": "/aws/ecs/dify",
                        "log_stream_name": "{instance_id}-dify",
                        "timezone": "UTC"
                    }
                ]
            }
        }
    }
}
EOF
    
    # Create Fluent Bit configuration
    cat > fluent-bit/fluent-bit-aws.conf << EOF
[SERVICE]
    Flush         1
    Grace         30
    Daemon        Off
    Log_Level     info
    Parsers_File  parsers.conf
    HTTP_Server   On
    HTTP_Listen   0.0.0.0
    HTTP_Port     2020

[INPUT]
    Name              tail
    Path              /var/log/dify/*.log
    Parser            json
    Tag               dify.*
    Refresh_Interval  5

[OUTPUT]
    Name                cloudwatch_logs
    Match               dify.*
    region              ${AWS_REGION}
    log_group_name      /aws/ecs/dify
    log_stream_prefix   fluent-bit-
    auto_create_group   true
EOF
    
    success "Deployment preparation completed"
}

# Deploy application
deploy_application() {
    log "Deploying Dify application..."
    
    # Load environment variables
    source .env.aws-secure
    
    # Start the application
    docker-compose -f config/docker-compose.aws-secure.yml up -d
    
    # Wait for services to be healthy
    log "Waiting for services to be ready..."
    sleep 30
    
    # Check service health
    if docker-compose -f config/docker-compose.aws-secure.yml ps | grep -q "Up"; then
        success "Application deployed successfully"
    else
        error "Application deployment failed"
    fi
}

# Main execution
main() {
    log "Starting Dify AWS secure deployment..."
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --domain)
                DOMAIN_NAME="$2"
                shift 2
                ;;
            --region)
                AWS_REGION="$2"
                shift 2
                ;;
            --ssl-method)
                SSL_METHOD="$2"
                shift 2
                ;;
            --enable-ecs)
                ENABLE_ECS="true"
                shift
                ;;
            --disable-alb)
                ENABLE_ALB="false"
                shift
                ;;
            --help)
                echo "Usage: $0 [OPTIONS]"
                echo "Options:"
                echo "  --domain DOMAIN       Set domain name"
                echo "  --region REGION       Set AWS region (default: us-east-1)"
                echo "  --ssl-method METHOD   SSL method: acm or letsencrypt (default: acm)"
                echo "  --enable-ecs          Deploy using ECS"
                echo "  --disable-alb         Skip ALB setup"
                echo "  --help                Show this help"
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                ;;
        esac
    done
    
    check_prerequisites
    setup_networking
    create_security_groups
    setup_database
    setup_redis
    setup_storage
    setup_ssl
    setup_alb
    prepare_deployment
    deploy_application
    
    success "Dify AWS secure deployment completed!"
    
    log "Next steps:"
    log "1. Validate SSL certificate if using ACM"
    log "2. Configure DNS to point to ALB: $ALB_DNS"
    log "3. Review security settings"
    log "4. Set up monitoring and alerts"
}

# Execute main function
main "$@"