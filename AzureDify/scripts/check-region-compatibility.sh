#!/bin/bash

# ===========================================
# AWS リージョン互換性チェックスクリプト
# ===========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Default region
AWS_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

log() {
    echo -e "${BLUE}[INFO] $1${NC}"
}

success() {
    echo -e "${GREEN}✅ $1${NC}"
}

warn() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

error() {
    echo -e "${RED}❌ $1${NC}"
}

# Check if service is available in region
check_service() {
    local service=$1
    local region=$2
    local description=$3
    
    case $service in
        "ec2")
            if aws ec2 describe-regions --region $region --query "Regions[?RegionName=='$region']" --output text &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        "rds")
            if aws rds describe-db-engine-versions --engine postgres --region $region --query "DBEngineVersions[0]" --output text &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        "elasticache")
            if aws elasticache describe-cache-engine-versions --engine redis --region $region --query "CacheEngineVersions[0]" --output text &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        "acm")
            if aws acm list-certificates --region $region &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        "guardduty")
            if aws guardduty list-detectors --region $region &>/dev/null; then
                success "$description: Available"
                return 0
            else
                warn "$description: Not Available (can be skipped)"
                return 2
            fi
            ;;
        "waf")
            if aws wafv2 list-web-acls --scope REGIONAL --region $region &>/dev/null; then
                success "$description: Available"
                return 0
            else
                warn "$description: Not Available (can be skipped)"
                return 2
            fi
            ;;
        "xray")
            if aws xray get-service-graph --region $region &>/dev/null 2>&1 || [[ $? -eq 254 ]]; then
                success "$description: Available"
                return 0
            else
                warn "$description: Not Available (optional)"
                return 2
            fi
            ;;
        "bedrock")
            if aws bedrock list-foundation-models --region $region &>/dev/null; then
                success "$description: Available"
                return 0
            else
                warn "$description: Not Available (optional for AI features)"
                return 2
            fi
            ;;
        "ecs")
            if aws ecs list-clusters --region $region &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        "cloudwatch")
            if aws cloudwatch list-metrics --region $region --max-records 1 &>/dev/null; then
                success "$description: Available"
                return 0
            else
                error "$description: Not Available"
                return 1
            fi
            ;;
        *)
            warn "$description: Unknown service"
            return 2
            ;;
    esac
}

# Check availability zones
check_availability_zones() {
    local region=$1
    
    log "Checking Availability Zones in $region..."
    
    AZ_COUNT=$(aws ec2 describe-availability-zones --region $region --query 'length(AvailabilityZones)' --output text 2>/dev/null || echo "0")
    
    if [[ $AZ_COUNT -ge 2 ]]; then
        success "Availability Zones: $AZ_COUNT (sufficient for HA deployment)"
        aws ec2 describe-availability-zones --region $region --query 'AvailabilityZones[].ZoneName' --output text | tr '\t' ' ' | sed 's/^/  Available: /'
    else
        error "Availability Zones: $AZ_COUNT (insufficient for HA deployment)"
        return 1
    fi
}

# Check pricing tier
check_pricing_info() {
    local region=$1
    
    log "Checking pricing information for $region..."
    
    # Known pricing multipliers (approximate)
    case $region in
        "us-east-1"|"us-west-2")
            success "Pricing Tier: Standard (1.0x)"
            ;;
        "eu-west-1"|"ap-southeast-1")
            success "Pricing Tier: Standard+ (1.1x)"
            ;;
        "ap-northeast-1")
            warn "Pricing Tier: Premium (1.15x)"
            ;;
        "ap-south-1"|"us-west-1")
            success "Pricing Tier: Standard (1.0x)"
            ;;
        "eu-central-1"|"ap-southeast-2")
            warn "Pricing Tier: Standard+ (1.1x)"
            ;;
        "af-south-1"|"ap-southeast-3"|"me-central-1")
            warn "Pricing Tier: Premium (1.2x+)"
            ;;
        "cn-"*)
            warn "Pricing Tier: Special (China regions require separate billing)"
            ;;
        "us-gov-"*)
            warn "Pricing Tier: Government (special pricing)"
            ;;
        *)
            warn "Pricing Tier: Unknown (check AWS pricing calculator)"
            ;;
    esac
}

# Check latency estimates
check_latency_estimates() {
    local region=$1
    
    log "Latency estimates from major cities:"
    
    case $region in
        "us-east-1")
            echo "  Tokyo: ~150ms, London: ~80ms, Sydney: ~200ms"
            ;;
        "us-west-2")
            echo "  Tokyo: ~120ms, London: ~150ms, Sydney: ~150ms"
            ;;
        "ap-northeast-1")
            echo "  Tokyo: ~10ms, London: ~250ms, Sydney: ~120ms"
            ;;
        "ap-southeast-1")
            echo "  Tokyo: ~80ms, London: ~180ms, Sydney: ~100ms"
            ;;
        "eu-west-1")
            echo "  Tokyo: ~250ms, London: ~20ms, Sydney: ~300ms"
            ;;
        "ap-southeast-2")
            echo "  Tokyo: ~120ms, London: ~300ms, Sydney: ~10ms"
            ;;
        *)
            echo "  Latency estimates not available for this region"
            ;;
    esac
}

# Generate deployment recommendation
generate_recommendation() {
    local region=$1
    local core_services_ok=$2
    local optional_services_ok=$3
    
    log "Deployment Recommendation for $region:"
    
    if [[ $core_services_ok -eq 0 ]]; then
        if [[ $optional_services_ok -eq 0 ]]; then
            success "✅ FULLY RECOMMENDED: All services available"
            echo "  → Use standard deployment: ./scripts/deploy-aws.sh --region $region"
        else
            success "✅ RECOMMENDED: Core services available, some optional features limited"
            echo "  → Use deployment with feature flags:"
            echo "    ./scripts/deploy-aws.sh --region $region"
            echo "    ./scripts/aws-security-hardening.sh --skip-guardduty --region $region"
        fi
    else
        error "❌ NOT RECOMMENDED: Core services unavailable"
        echo "  → Consider alternative regions:"
        echo "    us-east-1, us-west-2, eu-west-1, ap-northeast-1"
    fi
}

# Main execution
main() {
    echo "=============================================="
    echo "🔍 AWS Region Compatibility Checker for Dify"
    echo "=============================================="
    echo
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --region)
                AWS_REGION="$2"
                shift 2
                ;;
            --help)
                echo "Usage: $0 [OPTIONS]"
                echo "Options:"
                echo "  --region REGION    AWS region to check (default: us-east-1)"
                echo "  --help             Show this help"
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                exit 1
                ;;
        esac
    done
    
    log "Checking compatibility for region: $AWS_REGION"
    echo
    
    # Check AWS CLI configuration
    if ! aws sts get-caller-identity &>/dev/null; then
        error "AWS CLI not configured properly. Please run 'aws configure' first."
        exit 1
    fi
    
    # Core services check
    log "=== CORE SERVICES (Required) ==="
    core_failed=0
    
    check_service "ec2" "$AWS_REGION" "EC2" || ((core_failed++))
    check_service "ecs" "$AWS_REGION" "ECS" || ((core_failed++))
    check_service "rds" "$AWS_REGION" "RDS PostgreSQL" || ((core_failed++))
    check_service "elasticache" "$AWS_REGION" "ElastiCache Redis" || ((core_failed++))
    check_service "cloudwatch" "$AWS_REGION" "CloudWatch" || ((core_failed++))
    check_availability_zones "$AWS_REGION" || ((core_failed++))
    
    echo
    
    # Optional services check
    log "=== SECURITY SERVICES (Optional) ==="
    optional_failed=0
    
    check_service "acm" "$AWS_REGION" "Certificate Manager" || ((optional_failed++))
    check_service "guardduty" "$AWS_REGION" "GuardDuty" || ((optional_failed++))
    check_service "waf" "$AWS_REGION" "WAF v2" || ((optional_failed++))
    check_service "xray" "$AWS_REGION" "X-Ray Tracing" || ((optional_failed++))
    
    echo
    
    # AI services check  
    log "=== AI SERVICES (Optional) ==="
    check_service "bedrock" "$AWS_REGION" "Bedrock (AI Models)"
    
    echo
    
    # Additional information
    log "=== ADDITIONAL INFORMATION ==="
    check_pricing_info "$AWS_REGION"
    check_latency_estimates "$AWS_REGION"
    
    echo
    
    # Generate recommendation
    generate_recommendation "$AWS_REGION" "$core_failed" "$optional_failed"
    
    echo
    log "=== SUMMARY ==="
    if [[ $core_failed -eq 0 ]]; then
        success "Core Services: ✅ All Available"
    else
        error "Core Services: ❌ $core_failed Failed"
    fi
    
    if [[ $optional_failed -eq 0 ]]; then
        success "Optional Services: ✅ All Available"
    elif [[ $optional_failed -le 2 ]]; then
        warn "Optional Services: ⚠️ $optional_failed Limited"
    else
        warn "Optional Services: ⚠️ $optional_failed Unavailable"
    fi
    
    echo
    log "Next steps:"
    if [[ $core_failed -eq 0 ]]; then
        echo "1. Proceed with deployment using recommended commands above"
        echo "2. Review optional service limitations if any"
        echo "3. Consider cost and latency for your use case"
    else
        echo "1. Choose a different region with full compatibility"
        echo "2. Recommended regions: us-east-1, ap-northeast-1, eu-west-1"
        echo "3. Re-run this script with: $0 --region <alternative-region>"
    fi
}

# Execute main function
main "$@"