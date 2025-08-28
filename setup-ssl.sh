#!/bin/bash

# SSL Certificate Setup Script for Dify HTTPS

set -e

CERT_DIR="/root/certs"
NGINX_DIR="/root/nginx"

echo "Setting up SSL certificates for Dify HTTPS deployment..."

# Create certificates directory if it doesn't exist
mkdir -p "$CERT_DIR"

# Method 1: Self-signed certificates (for development/testing)
create_self_signed() {
    echo "Creating self-signed SSL certificates..."
    
    # Generate private key
    openssl genrsa -out "$CERT_DIR/server.key" 2048
    
    # Create certificate signing request
    openssl req -new -key "$CERT_DIR/server.key" -out "$CERT_DIR/server.csr" -subj "/C=JP/ST=Tokyo/L=Tokyo/O=Dify/CN=localhost"
    
    # Generate self-signed certificate
    openssl x509 -req -days 365 -in "$CERT_DIR/server.csr" -signkey "$CERT_DIR/server.key" -out "$CERT_DIR/server.crt"
    
    # Set permissions
    chmod 600 "$CERT_DIR/server.key"
    chmod 644 "$CERT_DIR/server.crt"
    
    echo "Self-signed certificates created successfully!"
    echo "Certificate: $CERT_DIR/server.crt"
    echo "Private Key: $CERT_DIR/server.key"
}

# Method 2: Let's Encrypt certificates (for production)
setup_letsencrypt() {
    local domain=$1
    local email=$2
    
    if [ -z "$domain" ] || [ -z "$email" ]; then
        echo "Usage: setup_letsencrypt <domain> <email>"
        return 1
    fi
    
    echo "Setting up Let's Encrypt certificates for domain: $domain"
    
    # Install certbot if not present
    if ! command -v certbot &> /dev/null; then
        echo "Installing certbot..."
        apt-get update
        apt-get install -y certbot python3-certbot-nginx
    fi
    
    # Stop any existing nginx to free port 80
    docker-compose -f docker-compose-dify-https.yml stop nginx 2>/dev/null || true
    
    # Get certificate
    certbot certonly --standalone \
        --email "$email" \
        --agree-tos \
        --non-interactive \
        --domains "$domain"
    
    # Copy certificates to our directory
    cp "/etc/letsencrypt/live/$domain/fullchain.pem" "$CERT_DIR/server.crt"
    cp "/etc/letsencrypt/live/$domain/privkey.pem" "$CERT_DIR/server.key"
    
    # Set permissions
    chmod 600 "$CERT_DIR/server.key"
    chmod 644 "$CERT_DIR/server.crt"
    
    echo "Let's Encrypt certificates set up successfully!"
    echo "Remember to set up auto-renewal with: certbot renew --dry-run"
}

# Check command line arguments
case "${1:-self-signed}" in
    "self-signed")
        create_self_signed
        ;;
    "letsencrypt")
        setup_letsencrypt "$2" "$3"
        ;;
    *)
        echo "Usage: $0 [self-signed|letsencrypt <domain> <email>]"
        echo "  self-signed: Create self-signed certificates (default)"
        echo "  letsencrypt: Use Let's Encrypt for production certificates"
        echo "Example: $0 letsencrypt example.com admin@example.com"
        exit 1
        ;;
esac

echo "SSL setup complete!"
echo ""
echo "Next steps:"
echo "1. Start Dify with HTTPS: docker-compose -f docker-compose-dify-https.yml up -d"
echo "2. Access Dify at: https://localhost (or your domain)"
echo "3. For production, consider using Let's Encrypt certificates"