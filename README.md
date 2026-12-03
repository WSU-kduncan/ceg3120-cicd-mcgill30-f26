# CEG 3120 CI/CD Projects 6 & 7

This repository holds a static website, a docker image to serve it, and the automated pipeline that builds and deploys it.

## Contents 

- [`web-content/`](web-content/) – the static website files
- [`Dockerfile`](Dockerfile) – used to build the image served by the container
- [`.github/workflows/`](.github/workflows/) – GitHub Actions workflow that builds and pushes the image to DockerHub repository
- [`deployment/`](deployment/) – refresh script, `webhook` hook definition, and `webhook` service file all used by the EC2 instance
- [`images/`](images/) – proof screenshots and the project diagram
- [`templates/`](templates/) – holds the Cloud Formation template that builds the VPC, Security Group, EIP, and EC2 Instance.

## Documentation
- [README-CI.md](README-CI.md) - how the GitHub Actions workflow builds the image and pushed it to the DockerHub. repository.
- [README-CD.md](README-CD.md) - how the EC2 instance, webhook listener, and GitHub webhook work together to deploy the new image automatically.
