# Nginx Configuration Files

This directory contains nginx configuration files for various use cases.

## Files

### default.conf
Basic nginx server configuration for serving static files.

**Installation:**
```bash
sudo cp default.conf /etc/nginx/sites-available/default
sudo nginx -t
sudo systemctl reload nginx
```

### reverse-proxy.conf
Configuration for using nginx as a reverse proxy to backend applications.

**Installation:**
```bash
sudo cp reverse-proxy.conf /etc/nginx/sites-available/my-app
sudo ln -s /etc/nginx/sites-available/my-app /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

**Usage:**
- Update the `upstream backend` section with your backend server addresses
- Update `server_name` with your domain name

### ssl.conf
Configuration for serving content over HTTPS with SSL/TLS certificates.

**Installation:**
```bash
sudo cp ssl.conf /etc/nginx/sites-available/my-app-ssl
sudo ln -s /etc/nginx/sites-available/my-app-ssl /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

**Prerequisites:**
- SSL certificate files must be present at the specified paths
- Update `server_name` with your domain name
- Update SSL certificate paths

## General Usage

1. Test configuration: `sudo nginx -t`
2. Reload nginx: `sudo systemctl reload nginx`
3. Restart nginx: `sudo systemctl restart nginx`
4. Check status: `sudo systemctl status nginx`

## Security Notes

- Always use HTTPS in production
- Keep nginx updated
- Use strong SSL/TLS settings
- Regularly update SSL certificates
- Monitor access and error logs
