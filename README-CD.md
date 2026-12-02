## Part 1 - EC2 Instance and Scripting a Refresh

### EC2 Instance Details

- **AMI:** Ubuntu Server 24.04 LTS, x86-64 `ami-014035e58e83d7505`
- **Instance type:** `t2.medium` with 2 vCPU's and 4 GB RAM
- **Volume:** 30GB gp3 root volume
- **Elastic IP:** attached so the address will stay the same after instance restart.

The instance is built from a CloudFormation template adapted from the sample template that was provided to us in Project 5.
I removed the NAT gateway, private subnet and changed it to `t2.medium` instance with an elastic IP. Docker is installed at boot.

**Security Group Configuration**

| Port | Source | Justification |
|------|--------|-----|
| 22 (SSH) | Home IP (`/32`) and `130.108.0.0/16` | SSH access only from Home and WSU addresses |
| 80 (HTTP) | `0.0.0.0/0` | The website has to be reachable from anywhere |
| 9000 (Webhook)| Home IP (`/32`) and GitHub's `hooks` IP ranges | The webhook listener, only GitHub and home addresses can reach it

The GitHub ranges come from the `hooks` list at [api.github.com/meta](https://api.github.com/meta).

### Docker Setup

Docker is installed on the instance whenever it boots using `UserData` section of the CloudFormation template holding:

```bash
sudo apt-get update
sudo apt-get install -y docker.io git
sudo systemctl enable --now docker
sudo usermod -aG docker ubuntu
```

After you log out and back in, the `docker` group will apply. To confirm it works:

```bash
docker --version
docker ps
```

### Testing on EC2 Instance

Pulled the image from my DockerHub repository and ran it:

```bash
docker pull ryanmcgill18/ceg3120-ci:latest
docker run -it --rm -p 80:80 ryanmcgill18/ceg3120-ci:latest
```

`-it` and `-d` flags for `docker run`
- `-it` runs the container in the foreground, uses terminal.
- `-d` runs it in the background and will keep it running even with a logout.

The server should not depend on an open terminal so running it using `-d` flag is best here.

To check the site is being served, I open `http://<elastic-ip>` in a browser.

### Refresh Script

[`deployment/refresh.sh`](deployment/refresh.sh) replaces the container currently running with the newest image:

1. Stops and removes the old container (`webapp`).
2. Pulls the `latest` image from DockerHub.
3. Starts a new container in the background with `--restart unless-stopped`

To test it, I ran `docker ps` before and after running the script and the container ID changes after the script runs.