# Project 7 Continuous Deployment

## Project Overview

### Goal

Whenever a new version tag is pushed to this repository it should result in the new version of the site running on an AWS EC2 instance, automatically. Project 7 extends the CI pipeline setup in Project 6 (see [README-CI.md](README-CI.md)) so that the image GitHub Actions pushes to DockerHub is automatically deployed.

### Tools and their roles

| Tool | Role |
|---|---|
| GitHub | Hosts the repository, a tag push starts CD pipeline |
| GitHub Actions | Builds the Docker image and pushes it to DockerHub |
| DockerHub | Stores the image and its `latest` verstion tags |
| GitHub Webhook | Sends a `workflow_run` payload whenever the workflow completes a successful run |
| AWS EC2 (Ubuntu 24.04) | Runs Docker and the container that serves the site on port 80 |
| webhook (adnanh) | Listens on port 9000, verifies the payload signature, and runs refresh script |
| refresh.sh | Stops and removes the old container, pulls `latest` and starts a new container with that version |
| CloudFormation | Builds a stack with a VPC, security group, Elastic IP, and EC2 instance | 

### Diagram

![CD project diagram](images/cd-11-diagram.png)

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

## Part 2 - Webhook Listener

### Configuring a `Webhook` Listener on the EC2 Instance

Used [adnanh's `webhook`](https://github.com/adnanh/webhook) to listen for requests from GitHub on the instance.

```bash
sudo apt-get install -y webhook
webhook -version
```

`webhook -version` then confirms the install

**Definition file:** [`deployment/hooks.json`](deployment/hooks.json) defines one hook with the ID `redeploy`. When the rulls pass it runs the refresh script. But only triggers when the following are true:

- The request's `X-Hub-Signature-256` header matches the signature of the body, made with a shared secret. This is how we confirm that the request came from GitHub.
- The `X-GitHub-Event` header is `workflow_run`.
- The payload's `action` is `completed`.
- The payload's `workflow_run.conclusion` is `success` so a failed build would never redeploy.

## Configuring a `webhook` Service on the EC2 Instance

[`deployment/webhook.service`](deployment/webhook.service) is a `systemd` unit file placed at `/etc/systemd/system/webhook.service`:

- `After=network.target docker.service` starts it after the network and docker are up
- `User=ubuntu` runs it as the account that's in the `docker` group so that the script is able to run Docker commands.
- `ExecStart` runs `webhook` with the hook definition file.
- `Restart=on-failure` restarts it if it crashes.
- `WantedBy=multi-user.target` makes it start upon boot once enabled.

To enable and start it:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now webhook
systemctl status webhook
```
The status shows `active (running)` and `enabled`.

## Part 3 - Sending Payload with GitHub Webhook

### Configuring a GitHub Webhook

In the repository under **Settings → Webhooks** I added a webhook with the following fields:

- **Payload URL:** `http://100.62.137.164:9000/hooks/redeploy`
- **Content type:** `application/json`
- **Secret:** the same secret that is in `deployment/hooks.json`
- **SSL verification:** enabled
- **Event trigger:** only on workflow runs

The chosen event trigger (workflow run) allows GitHub to send one whenever a workflow run changes state. The hook rules defined by the configuration file will only accept one that with `action: completed` and `workflow_run.conclusion: success`. So the payload will only arrive after the GitHub action fires and the image is pushed to DockerHub. 

**Why trigger on a workflow run rather than a push?**

a trigger on push would fire as soon as a commit or tag is pushed which is  before the Action has actually built the image. The refresh script pulls `latest`, so it could pull an older image and redeploy the previous version. With `workflow_run` it triggers after the run finishes, when the new image is already in DockerHub.

**Verifying a successful payload delivery** 

Can be verified under the webhook's recent deliveries in the repository settings. A successful delivery will provide a `200` response.
Addionaly, on the instance a `docker ps` before a payload delivery and one after should contain containers with different IDs.

**Server verification of payload source**

- **Signature check:** The hook definition requires the `X-Hub-Signature-256` header to match an HMAC-SHA256 of the request body using the shared secret, which only GitHub knows. 
- **Security group configuration:** Port 9000 will only accept connections from the webhook IP range that is published by GitHub, or my own IP addresses.

For further verification I sent a request without a signature. Webhook then returned `Hook rules were not satisified`. Additionaly the container ID did not change when running `docker ps` before and after the request.

### How the hook definition ties in to GitHub payload delivery

The GitHub webhook settings and the `deployment/hooks.json` must agree with eachother

| Webhook setting (what GitHub sends) | Where it is in `hooks.json` | What it does |
|---|---|---|
| URL ends in `/hooks/redeploy` | `"id": "redeploy"` | URL ending in hook's id allows request to be routed to this hook |
| Secret | The secret in the `payload-hmac-sha256` rule | Sends the result in the `X-Hub-Signature-256` header, then `webhook` rejects the request if it does not match |
| Event selected: Workflow runs | `X-GitHub-Event` header must equal the `workflow_run` | Only the chosen event is accepted |
| The workflow run finished | Payload `action` must equal `completed` | Ignores runs that are only requested or in progress |
| The workflow run's result | Payload `workflow_run.conclusion` must equal `success` | So a failed build never gets redeployed |
| Content type `application/json` | fields are read as JSON | Lets `webhook` find `action` and `workflow_run.conclusion` |

When all four of these rules pass, `webhook` runs the `refresh.sh` which pulls `latest` and replaces the container. If any rule fails, the log shows `Hook rules were not satisfied`.

### GitHub Webhooks vs. DockerHub Webhooks

| | GitHub webhook | DockerHub webhook |
|---|---|---|
| **What triggers it** | `workflow_run` sent when the action finshes | When an image is pushed to the DockerHub |repository
| **When in my pipeline** | When the Action finishes the build and push of the image | When a new image hits DockerHub |
| **Verifying the sender** | `X-Hub-Signature-256` | Post  to a defined URL |

For this deployment I would choose GitHub webhook because the current pipleine already runs through GitHub Actions. With GitHub webhook the event only arrives when the run completes successfully, and the recieving server is more capable of verifying the source of the payload with a shared secret.

## Testing and Proof

### 1. Instance and Security Group
![EC2 inbound rules](images/cd-01-ec2Inbound.png)

The EC2 instance is running, and its Security Group allows SSH, the site on port 80, and the `webhook` port 9000.

### 2. Docker on the instance
![Docker without sudo](images/cd-02-dockerNoSudo.png)

Docker installed, and `docker ps` runing without `sudo`.

### 3. Site from my image
![Container running](images/cd-03-containerRunning.png)

The container from my DockerHub image is running, and the site loads at the instance's public IP.

### 4. Refresh script
![docker ps after running refresh.sh](images/cd-04-afterScript.png)

After running `refresh.sh`, `docker ps` shows a new container ID running the `latest` image.

### 6. Hook loaded
![webhook log showing hook loaded](images/cd-06-webhook.png)

Webhook log shows the definition file loaded and the `redeploy` hook available.

### 7. Service
![webhook service status after reboot](images/cd-07-restartPolicy.png)
`systemctl status webhook` shows the service is enabled and active (running)

### 8. Payload delivery
![GitHub recent deliveries](images/cd-08-recentDelivery.png)

GitHub's recent deliveries shows a successful delivery of the `workflow_run`.

### 9. Negative test
![Unsigned request rejected](images/cd-09-negativeTest.png)

A request without a valid signature was rejected

### 10. End to end
![Before the tag push](images/cd-10a-before.png)

Before pushing a new tag, `docker ps` and the site show the current container ID and the old version of the site.

![After the tag push](images/cd-10b-after.png)
After pushing a new tag, `docker ps` shows a new container ID and the site shows my change.

## Sources

- [adnanh's `webhook`](https://github.com/adnanh/webhook) – installing the listener and understanding hook definitions.
- [`webhook` Hook Rules](https://github.com/adnanh/webhook/blob/master/docs/Hook-Rules.md) – writing the signature check and the match rules in `hooks.json`.
- [GitHub – Creating webhooks](https://docs.github.com/en/webhooks/using-webhooks/creating-webhooks) – configuring the repository webhook.
- [GitHub – Validating webhook deliveries](https://docs.github.com/en/webhooks/using-webhooks/validating-webhook-deliveries) – how `X-Hub-Signature-256` works.
- [GitHub – Webhook events and payloads](https://docs.github.com/en/webhooks/webhook-events-and-payloads) – comparing events to choose `workflow_run`.
- [GitHub – Viewing webhook deliveries](https://docs.github.com/en/webhooks/testing-and-troubleshooting-webhooks/viewing-webhook-deliveries) – verifying deliveries.
- [Docker – DockerHub webhooks](https://docs.docker.com/docker-hub/repos/manage/webhooks/) – comparing DockerHub webhooks with GitHub webhooks.
- [Linux Handbook – How to Create a `systemd` Service](https://linuxhandbook.com/create-systemd-services/) – writing `webhook.service`.
- [GitHub API meta endpoint](https://api.github.com/meta) – GitHub's webhook IP ranges (`hooks` list) for the security group.

### Generative AI Use

I used **Claude (Anthropic)** as a troubleshooting aid when I was having trouble getting `hooks.json` to successfully trigger. There was a simple mixup of the `X-GitHub-Event` and `action` parmeter sources with header vs. payload being in the wrong position, but Claude was quick to point out this mistake. 