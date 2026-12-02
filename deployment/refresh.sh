#!/bin/bash
# Stop and remove the container
docker stop webapp
docker rm webapp

# Pull the latest image from DockerHub
docker pull ryanmcgill18/ceg3120-ci:latest

# Start the new container in the background that restarts with Docker
docker run -d --name webapp --restart unless-stopped -p 80:80 ryanmcgill18/ceg3120-ci:latest
