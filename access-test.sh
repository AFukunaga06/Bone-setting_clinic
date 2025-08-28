#!/bin/bash

# AI Workspace 2025 - Access Test Script

set -e

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_header() {
    echo -e "${BLUE}"
    echo "=================================================="
    echo "🧪 AI Workspace 2025 - Access Test"
    echo "=================================================="
    echo -e "${NC}"
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}ℹ️  $1${NC}"
}

test_service() {
    local service_name="$1"
    local url="$2"
    local expected_status="$3"
    
    echo -n "Testing $service_name... "
    
    status_code=$(curl -k -s -o /dev/null -w "%{http_code}" "$url" || echo "000")
    
    if [ "$status_code" = "$expected_status" ]; then
        print_success "$service_name OK (Status: $status_code)"
        return 0
    else
        print_error "$service_name FAILED (Status: $status_code, Expected: $expected_status)"
        return 1
    fi
}

main() {
    print_header
    
    echo "Starting comprehensive access tests..."
    echo ""
    
    # Test basic connectivity
    echo "🔍 Basic Connectivity Tests"
    echo "=========================="
    
    test_service "Health Check" "https://localhost/health" "200"
    test_service "Web Interface" "https://localhost" "200"
    test_service "Console API" "https://localhost/console/api/health" "200"
    
    echo ""
    
    # Test HTTP to HTTPS redirect
    echo "🔒 HTTPS Redirect Test"
    echo "====================="
    
    redirect_status=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost/" || echo "000")
    if [ "$redirect_status" = "301" ]; then
        print_success "HTTP to HTTPS redirect working"
    else
        print_error "HTTP to HTTPS redirect failed (Status: $redirect_status)"
    fi
    
    echo ""
    
    # Test SSL Certificate
    echo "🔐 SSL Certificate Test"
    echo "======================="
    
    if openssl s_client -connect localhost:443 -servername localhost < /dev/null 2>/dev/null | openssl x509 -noout -subject 2>/dev/null; then
        print_success "SSL certificate is valid"
        cert_info=$(openssl s_client -connect localhost:443 -servername localhost < /dev/null 2>/dev/null | openssl x509 -noout -subject -dates 2>/dev/null)
        print_info "$cert_info"
    else
        print_error "SSL certificate test failed"
    fi
    
    echo ""
    
    # Test Docker Services
    echo "🐳 Docker Services Status"
    echo "========================="
    
    services=(
        "dify-nginx:nginx"
        "root-api-1:api"
        "root-web-1:web"
        "root-worker-1:worker"
        "root-db-1:database"
        "root-redis-1:redis"
        "root-weaviate-1:vector-db"
    )
    
    for service in "${services[@]}"; do
        container_name="${service%%:*}"
        service_name="${service##*:}"
        
        if docker ps --format "table {{.Names}}" | grep -q "^$container_name$"; then
            status=$(docker inspect --format='{{.State.Status}}' "$container_name" 2>/dev/null || echo "not found")
            if [ "$status" = "running" ]; then
                print_success "$service_name ($container_name) is running"
            else
                print_error "$service_name ($container_name) status: $status"
            fi
        else
            print_error "$service_name ($container_name) not found"
        fi
    done
    
    echo ""
    
    # Test API Endpoints
    echo "🔌 API Endpoints Test"
    echo "===================="
    
    # Test if API is responding
    api_health=$(curl -k -s "https://localhost/v1/health" 2>/dev/null || echo "failed")
    if [[ "$api_health" == *"healthy"* ]] || [[ "$api_health" == *"ok"* ]]; then
        print_success "API endpoint is responding"
    else
        print_error "API endpoint test failed"
    fi
    
    echo ""
    
    # Test Resource Usage
    echo "📊 Resource Usage"
    echo "================"
    
    # Memory usage
    total_mem=$(free -m | awk '/^Mem:/{print $2}')
    used_mem=$(free -m | awk '/^Mem:/{print $3}')
    mem_percent=$((used_mem * 100 / total_mem))
    print_info "Memory: ${used_mem}MB / ${total_mem}MB (${mem_percent}%)"
    
    # Disk usage
    disk_usage=$(df -h / | awk 'NR==2{print $3 " / " $2 " (" $5 ")"}')
    print_info "Disk: $disk_usage"
    
    # Docker stats
    print_info "Docker containers resource usage:"
    docker stats --no-stream --format "table {{.Container}}\t{{.CPUPerc}}\t{{.MemUsage}}" | head -8
    
    echo ""
    
    # Summary
    echo "📋 Access Information"
    echo "===================="
    print_info "Web Interface: https://localhost"
    print_info "                https://$(curl -s ifconfig.me) (external IP)"
    print_info "API Endpoint:  https://localhost/v1/"
    print_info "Console API:   https://localhost/console/api/"
    print_info "Health Check:  https://localhost/health"
    
    echo ""
    print_info "For external access with domain:"
    print_info "1. Update DNS: ai-workspace-2025.xvps.jp → $(curl -s ifconfig.me)"
    print_info "2. Get Let's Encrypt certificate"
    print_info "3. Access: https://ai-workspace-2025.xvps.jp"
    
    echo ""
    echo "🎉 Test completed!"
}

main "$@"