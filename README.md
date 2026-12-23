```text
 _                    _   ____             _             _
| |    ___   ___ __ _| | |  _ \  _____   __| |_ __ _  ___| | __
| |   / _ \ / __/ _` | | | | | |/ _ \ \ / /| __/ _` |/ __| |/ /
| |__| (_) | (_| (_| | | | |_| |  __/\ V /| || (_| | (__|   <
|_____\___/ \___\__,_|_| |____/ \___| \_/ \__\__,_|\___|_|\_\


                 .-----------------------------------------------.
                 |  o  local-devstack :: local environment        |
                 |------------------------------------------------|
                 |      $ docker compose up                       |
                 |                                                |
                 |     +--------+    +--------+    +--------+     |
                 |     |   BD   | -> |   API  | -> |   UI   |     |
                 |     +--------+    +--------+    +--------+     |
                 |                                                |
                 |  [OK] Your local environment is ready to build.|
                 '------------------------------------------------'
                              \____________________/
                                   |        |
                               ___ |________|___
                              /________________\
                             /__[]__[]__[]__[]__\

```

Local DevStack provides a reproducible, container-based development environment for running APIs, databases, and supporting services consistently across local machines.

Clone the project, adapt the Compose configuration to your needs, and run your services in a shared local stack instead of configuring each dependency manually. The repository includes practical service examples, database seed data, and test-data mocks to help teams bootstrap and validate integrations quickly

Legacy MinIO data under `svc/minio/data/` is local runtime data and is ignored by Git. The current RustFS service uses a separate Docker volume; the legacy data is not automatically migrated or deleted.

## Project information 📑

- 📂 **Applications** - each application should have a folder and contain its own separate informations

- 📂 **Databases** - database scripts for create tables and insert

- 📂 **Scripts** - applications scripts shell to configure database and APis in container, called docker-compose file

- 🐋 **Docker-compose** - to configure services, containers and ports of database 


## Setup 🔧
To configure the database in a local environment, follow these steps. Note that for each project script you run, you must grant permission using chmod.

- Before running the project, configure access permission for this script. Enter the command in terminal (WSL, PowerShell, CMD, etc)

```bash
chmod +x scripts/run.sh
chmod +x devstack
```

## Container Management 🐳

### Starting Containers
To start all containers and set up the environment:

```bash
./devstack -up
```

This command will:
- Start all Docker containers defined in the docker-compose.yml
- Execute database setup scripts
- Configure APIs and services

### Upgrading an existing catalog database

For **production** and its restored-copy rehearsal, use the [guarded production runbook](database/mysql/cafedebugdb/migrations/production/README.md) even with complete playback data. Keep playback nullable through guest cutover and verification. Enforce complete playback in a later window. Keep local setup, seeding and standalone strict enforcement out of this sequence.

Fresh local databases receive the catalog schema and playback fixtures at setup. For an existing local volume with complete playback, follow [catalog](database/mysql/cafedebugdb/migrations/001-public-episode-catalog/README.md), [episode version](database/mysql/cafedebugdb/migrations/002-episode-version/README.md) and [guest migration](database/mysql/cafedebugdb/migrations/003-episode-guests/README.md) in order before restarting the API.

### Testing episode migrations

The [Episode migrations workflow](.github/workflows/episode-migrations.yml) runs on pull requests and on pushes that change the catalog, shell scripts, Compose file or workflow. It checks shell syntax and Compose configuration, tests guest review decisions, then rehearses fresh setup, guest recovery and playback enforcement. The rehearsals create and remove their own network-isolated MySQL 8.0 containers. They require no database credentials, running stack or private media manifest.

Run the same tests locally from the repository root with Python 3 and Docker.

```bash
cd database/mysql/cafedebugdb/migrations
(cd 003-episode-guests && python3 -B -m unittest -v test_review)
python3 -B 003-episode-guests/rehearse.py
python3 -B production/test-production.py
python3 -B production/test-production.py --complete
```

### Stopping Containers
To stop all containers and clean up the environment:

```bash
./devstack -d
```

This command will:
- Ask for confirmation before removing this devstack's containers, volumes, and images
- Remove orphaned containers created by previous versions of this Compose configuration
- Pull the current service images from Docker Hub during the next `./devstack -up`

It does not run global Docker cleanup commands such as `docker system prune`, `docker volume prune`,
or `docker rmi -f $(docker images -q)`, because those can remove resources belonging to other local
projects.

### Environment Status
To inspect current container/service status:

```bash
./devstack status
```

This command will:
- Show Docker daemon availability
- Show compose service status
- Run quick MySQL and RustFS checks

### Environment Doctor
To run a full diagnostic suite:

```bash
./devstack doctor
```

This command will:
- Validate Docker and Compose availability
- Validate compose configuration
- Verify core services are running
- Execute MySQL and RustFS health checks

### Devstack Version
To show current `devstack` version from `.env`:

```bash
./devstack version
```

This command reads one of these keys from `.env`:
- `DEVSTACK_VERSION`
- `LOCAL_DEVSTACK_VERSION`
- `VERSION`

## Use `devstack` Without `./`

The repository path is different for each user. Run the commands below from inside the repo root, so the current path is captured automatically.

### zsh (macOS/Linux)

```bash
echo "alias devstack=\"$(pwd)/devstack\"" >> ~/.zshrc
source ~/.zshrc
```

### bash (Linux/macOS)

```bash
echo "alias devstack=\"$(pwd)/devstack\"" >> ~/.bashrc
source ~/.bashrc
```

If your system uses `~/.bash_profile` instead of `~/.bashrc`, add the same alias there.

### PowerShell (Windows)

This requires `bash` available in PowerShell (Git Bash or WSL in PATH).

```powershell
$repo = (Get-Location).Path
if (!(Test-Path $PROFILE)) { New-Item -ItemType File -Path $PROFILE -Force | Out-Null }
Add-Content $PROFILE "`nfunction devstack { bash '$repo/devstack' @args }"
. $PROFILE
```

### Verify

```bash
devstack -h
```


For generate users data

```bash
  chmod +x data-generator.sh
```

- To generate users data

```bash
 ./data-generator.sh
```

## Tests and Run 🧪
For test you connection database in DBaver following this steps:

![alt text](dbeaver.png)

- Server Host: localhost
- Port: 3307  (the door mapped in your docker-compose.yml)
- Username: root (the door mapped in your docker-compose.yml)
- Password: root (the door mapped in your docker-compose.yml)
