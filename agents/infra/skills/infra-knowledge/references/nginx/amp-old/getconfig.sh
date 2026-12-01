#!/bin/bash

# Get nginx configs from /etc/nginx/sites-available/ to ./amp/

sudo cp /etc/nginx/sites-available/default ./amp/

sudo cp /etc/nginx/sites-available/rokkasa.com ./amp/
