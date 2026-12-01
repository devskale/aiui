#!/bin/bash

# Push nginx configs to /etc/nginx/sites-available/

sudo cp ./amp/default /etc/nginx/sites-available/

sudo cp ./amp/rokkasa.com /etc/nginx/sites-available/

# Reload nginx to apply changes

sudo nginx -s reload
