#!/bin/bash

# Start Dify with HTTPS Support

set -e

echo "Starting Dify with HTTPS support..."

# Check if certificates exist
if [ ! -f "/root/certs/server.crt" ] || [ ! -f "/root/certs/server.key" ]; then
    echo "SSL certificates not found. Creating self-signed certificates..."
    ./setup-ssl.sh self-signed
fi

# Stop any existing containers
echo "Stopping existing containers..."
docker-compose -f docker-compose-dify-https.yml down 2>/dev/null || true

# Pull latest images
echo "Pulling latest Docker images..."
docker-compose -f docker-compose-dify-https.yml pull

# Start services
echo "Starting Dify services with HTTPS..."
docker-compose -f docker-compose-dify-https.yml up -d

# Wait for services to start
echo "Waiting for services to start..."
sleep 10

# Check service status
echo "Checking service status..."
docker-compose -f docker-compose-dify-https.yml ps

echo ""
echo "🎉 Dify with HTTPS is starting up!"
echo ""
echo "Services:"
echo "  • Web Interface: https://localhost"
echo "  • API Endpoint: https://localhost/v1/"
echo "  • Console API: https://localhost/console/api/"
echo "  • Health Check: https://localhost/health"
echo ""
echo "Note: If using self-signed certificates, your browser will show a security warning."
echo "      You can safely proceed by clicking 'Advanced' and 'Continue to localhost'."
echo ""
echo "To view logs: docker-compose -f docker-compose-dify-https.yml logs -f"
echo "To stop: docker-compose -f docker-compose-dify-https.yml down"