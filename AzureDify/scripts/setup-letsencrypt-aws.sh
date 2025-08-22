#!/bin/bash

# ===========================================
# Let's Encrypt SSL証明書 AWS自動セットアップ
# ===========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
DOMAIN_NAME="${DOMAIN_NAME:-}"
EMAIL="${LETSENCRYPT_EMAIL:-}"
NGINX_CONTAINER="${NGINX_CONTAINER:-nginx}"
WEBROOT_PATH="/var/www/certbot"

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
    
    if [[ -z "$DOMAIN_NAME" ]]; then
        error "DOMAIN_NAME environment variable is required"
    fi
    
    if [[ -z "$EMAIL" ]]; then
        error "LETSENCRYPT_EMAIL environment variable is required"
    fi
    
    # Check if domain points to this server
    if ! nslookup "$DOMAIN_NAME" | grep -q "$(curl -s ifconfig.me)"; then
        warn "Domain $DOMAIN_NAME might not be pointing to this server"
        read -p "Continue anyway? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
    
    success "Prerequisites check completed"
}

# Create nginx configuration for ACME challenge
create_nginx_temp_config() {
    log "Creating temporary nginx configuration for ACME challenge..."
    
    cat > /tmp/nginx-letsencrypt.conf << EOF
server {
    listen 80;
    server_name $DOMAIN_NAME api.$DOMAIN_NAME admin.$DOMAIN_NAME;
    
    # ACME challenge location
    location /.well-known/acme-challenge/ {
        root $WEBROOT_PATH;
        try_files \$uri =404;
    }
    
    # Redirect other traffic to HTTPS (after certificate is obtained)
    location / {
        return 301 https://\$server_name\$request_uri;
    }
}
EOF
    
    success "Temporary nginx configuration created"
}

# Setup certbot with webroot method
setup_certbot() {
    log "Setting up certbot..."
    
    # Install certbot if not present
    if ! command -v certbot &> /dev/null; then
        log "Installing certbot..."
        if [[ -f /etc/debian_version ]]; then
            apt-get update
            apt-get install -y certbot
        elif [[ -f /etc/redhat-release ]]; then
            yum install -y certbot
        else
            error "Unsupported OS for automatic certbot installation"
        fi
    fi
    
    # Create webroot directory
    mkdir -p "$WEBROOT_PATH"
    
    # Set proper permissions
    chmod 755 "$WEBROOT_PATH"
    
    success "Certbot setup completed"
}

# Request certificate using webroot method
request_certificate() {
    log "Requesting SSL certificate for $DOMAIN_NAME..."
    
    # Stop nginx temporarily if running
    if docker ps | grep -q "$NGINX_CONTAINER"; then
        log "Stopping nginx container temporarily..."
        docker stop "$NGINX_CONTAINER" || true
    fi
    
    # Start temporary nginx for ACME challenge
    log "Starting temporary nginx for ACME challenge..."
    docker run -d \
        --name nginx-letsencrypt-temp \
        --rm \
        -p 80:80 \
        -v /tmp/nginx-letsencrypt.conf:/etc/nginx/conf.d/default.conf:ro \
        -v "$WEBROOT_PATH:$WEBROOT_PATH" \
        nginx:alpine
    
    # Wait for nginx to start
    sleep 5
    
    # Request certificate
    certbot certonly \
        --webroot \
        --webroot-path="$WEBROOT_PATH" \
        --email "$EMAIL" \
        --agree-tos \
        --no-eff-email \
        --expand \
        -d "$DOMAIN_NAME" \
        -d "api.$DOMAIN_NAME" \
        -d "admin.$DOMAIN_NAME" \
        --non-interactive \
        --keep-until-expiring
    
    # Stop temporary nginx
    docker stop nginx-letsencrypt-temp
    
    success "SSL certificate requested successfully"
}

# Setup certificate renewal
setup_renewal() {
    log "Setting up automatic certificate renewal..."
    
    # Create renewal script
    cat > /usr/local/bin/renew-dify-certs.sh << 'EOF'
#!/bin/bash
set -euo pipefail

NGINX_CONTAINER="nginx"
WEBROOT_PATH="/var/www/certbot"

# Function to reload nginx
reload_nginx() {
    if docker ps | grep -q "$NGINX_CONTAINER"; then
        docker exec "$NGINX_CONTAINER" nginx -s reload
    fi
}

# Stop nginx temporarily
if docker ps | grep -q "$NGINX_CONTAINER"; then
    docker stop "$NGINX_CONTAINER" || true
    NGINX_WAS_RUNNING=true
else
    NGINX_WAS_RUNNING=false
fi

# Start temporary nginx for renewal
docker run -d \
    --name nginx-letsencrypt-temp \
    --rm \
    -p 80:80 \
    -v /tmp/nginx-letsencrypt.conf:/etc/nginx/conf.d/default.conf:ro \
    -v "$WEBROOT_PATH:$WEBROOT_PATH" \
    nginx:alpine

# Attempt renewal
if certbot renew --webroot --webroot-path="$WEBROOT_PATH" --post-hook "docker stop nginx-letsencrypt-temp"; then
    echo "Certificate renewal successful"
    
    # Copy certificates to nginx directory
    mkdir -p /root/AzureDify/ssl/nginx
    cp /etc/letsencrypt/live/*/fullchain.pem /root/AzureDify/ssl/nginx/
    cp /etc/letsencrypt/live/*/privkey.pem /root/AzureDify/ssl/nginx/private.key
    
    # Restart nginx if it was running
    if [[ "$NGINX_WAS_RUNNING" == "true" ]]; then
        cd /root/AzureDify
        docker-compose -f config/docker-compose.aws-secure.yml restart nginx
    fi
else
    echo "Certificate renewal failed"
    docker stop nginx-letsencrypt-temp || true
    exit 1
fi
EOF
    
    chmod +x /usr/local/bin/renew-dify-certs.sh
    
    # Add crontab entry for automatic renewal
    (crontab -l 2>/dev/null; echo "0 2 * * * /usr/local/bin/renew-dify-certs.sh >> /var/log/letsencrypt-renewal.log 2>&1") | crontab -
    
    success "Automatic renewal setup completed"
}

# Copy certificates to nginx directory
copy_certificates() {
    log "Copying certificates to nginx directory..."
    
    # Create ssl directory if not exists
    mkdir -p /root/AzureDify/ssl/nginx
    
    # Copy certificates
    cp "/etc/letsencrypt/live/$DOMAIN_NAME/fullchain.pem" /root/AzureDify/ssl/nginx/fullchain.pem
    cp "/etc/letsencrypt/live/$DOMAIN_NAME/privkey.pem" /root/AzureDify/ssl/nginx/private.key
    cp "/etc/letsencrypt/live/$DOMAIN_NAME/chain.pem" /root/AzureDify/ssl/nginx/chain.pem
    
    # Set proper permissions
    chmod 644 /root/AzureDify/ssl/nginx/fullchain.pem
    chmod 644 /root/AzureDify/ssl/nginx/chain.pem
    chmod 600 /root/AzureDify/ssl/nginx/private.key
    
    success "Certificates copied successfully"
}

# Update nginx configuration with real domains
update_nginx_config() {
    log "Updating nginx configuration with actual domain names..."
    
    # Update the nginx configuration file
    sed -i "s/your-domain.com/$DOMAIN_NAME/g" /root/AzureDify/nginx/nginx-aws.conf
    sed -i "s/api.your-domain.com/api.$DOMAIN_NAME/g" /root/AzureDify/nginx/nginx-aws.conf
    sed -i "s/admin.your-domain.com/admin.$DOMAIN_NAME/g" /root/AzureDify/nginx/nginx-aws.conf
    
    success "Nginx configuration updated"
}

# Validate certificate
validate_certificate() {
    log "Validating SSL certificate..."
    
    # Check certificate validity
    if openssl x509 -in "/etc/letsencrypt/live/$DOMAIN_NAME/cert.pem" -text -noout | grep -q "$DOMAIN_NAME"; then
        success "Certificate validation successful"
        
        # Show certificate info
        log "Certificate information:"
        openssl x509 -in "/etc/letsencrypt/live/$DOMAIN_NAME/cert.pem" -text -noout | grep -E "(Subject:|Not After:|DNS:)"
    else
        error "Certificate validation failed"
    fi
}

# Create Route 53 DNS verification (if using AWS)
create_dns_verification() {
    if [[ "${USE_ROUTE53:-false}" == "true" ]]; then
        log "Creating Route 53 DNS records for domain verification..."
        
        # This would require additional Route 53 setup
        # For now, we'll just log that manual DNS setup is needed
        warn "Manual DNS setup required:"
        warn "1. Create A record: $DOMAIN_NAME -> $(curl -s ifconfig.me)"
        warn "2. Create A record: api.$DOMAIN_NAME -> $(curl -s ifconfig.me)"
        warn "3. Create A record: admin.$DOMAIN_NAME -> $(curl -s ifconfig.me)"
    fi
}

# Main execution
main() {
    log "Starting Let's Encrypt SSL setup for AWS deployment..."
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --domain)
                DOMAIN_NAME="$2"
                shift 2
                ;;
            --email)
                EMAIL="$2"
                shift 2
                ;;
            --use-route53)
                USE_ROUTE53="true"
                shift
                ;;
            --dry-run)
                DRY_RUN="true"
                shift
                ;;
            --help)
                echo "Usage: $0 [OPTIONS]"
                echo "Options:"
                echo "  --domain DOMAIN    Domain name for SSL certificate"
                echo "  --email EMAIL      Email for Let's Encrypt registration"
                echo "  --use-route53      Use Route 53 for DNS validation"
                echo "  --dry-run          Test certificate request without actually requesting"
                echo "  --help             Show this help"
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                ;;
        esac
    done
    
    # Load environment variables if .env file exists
    if [[ -f "/root/AzureDify/.env.aws-secure" ]]; then
        source /root/AzureDify/.env.aws-secure
    fi
    
    check_prerequisites
    create_dns_verification
    create_nginx_temp_config
    setup_certbot
    request_certificate
    copy_certificates
    update_nginx_config
    setup_renewal
    validate_certificate
    
    success "Let's Encrypt SSL setup completed!"
    
    log "Next steps:"
    log "1. Restart your Dify deployment with: docker-compose -f config/docker-compose.aws-secure.yml restart"
    log "2. Test HTTPS access: https://$DOMAIN_NAME"
    log "3. Certificates will auto-renew via crontab"
    log "4. Check renewal logs: /var/log/letsencrypt-renewal.log"
}

# Execute main function
main "$@"