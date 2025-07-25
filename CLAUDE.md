# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Docker-based development environment that provides containerized database services (MariaDB, PostgreSQL, Redis, Tibero) for local development. The project is primarily written in Bash scripts with Docker Compose orchestration, and documentation is in Korean.

## Essential Commands

### Service Management
```bash
# Start all services
./scripts/start-all.sh

# Start specific services only
./scripts/start-db.sh mariadb redis  # Example: MariaDB and Redis only

# Stop all services
./scripts/stop-all.sh

# Initialize Tibero (required after first container start)
./scripts/start-db.sh tibero
./scripts/init-tibero.sh
```

### Database CLI Tools
```bash
# MariaDB CLI helper
./scripts/mariadb-cli.sh backup              # Backup database
./scripts/mariadb-cli.sh restore             # Restore database
./scripts/mariadb-cli.sh sql                 # Access SQL prompt
./scripts/mariadb/create-user.sh             # Create database users

# Tibero CLI helper
./scripts/tibero-cli.sh backup               # Backup database
./scripts/tibero-cli.sh restore              # Restore database
./scripts/tibero-cli.sh sql                  # Access SQL prompt
./scripts/tibero-cli.sh status               # Check database status
```

### Health Checks
```bash
# Check service status
docker-compose ps

# View logs
docker logs -f dev-mariadb
docker logs -f dev-postgres
docker logs -f dev-redis
docker logs -f dev-tibero
```

## Architecture and Key Design Patterns

### Modular Service Architecture
- Each database service has its own directory with standardized structure:
  - `docker-compose.{service}.yml` - Service-specific Docker Compose configuration
  - `Dockerfile` - Custom image definition with development tools (pv, vim, etc.)
  - `init/` - Initialization scripts executed on first container start
  - Service-specific helper scripts in `scripts/`

### Port Mapping Strategy
Services use non-standard ports to avoid conflicts:
- MariaDB: 13306 (internal: 3306)
- PostgreSQL: 15432 (internal: 5432)
- Redis: 16379 (internal: 6379)
- Tibero: 18629/18630 (internal: 8629/8630)

### Environment Configuration
- All service configurations centralized in `.env` file
- Environment variables follow naming pattern: `{SERVICE}_*` (e.g., `MARIADB_PORT`, `POSTGRES_USER`)
- Scripts automatically load relevant environment variables

### Data Persistence
- Data stored in `./data/{service}/` directories
- Backup/restore functionality uses `./dump/` directories for each service
- All data directories are gitignored

### Cross-Platform Considerations
- Scripts handle both Linux/macOS and Windows (WSL) environments
- Progress indicators (pv) run inside containers to avoid host dependencies
- File path handling compatible with Windows paths

### Security Considerations
- This is a development-only setup with hardcoded passwords
- Tibero requires commercial license files (stored in `tibero/license/`)
- All sensitive files are gitignored

## Important Implementation Details

### Progress Indication
- Backup/restore operations use `pv` (Pipe Viewer) for progress display
- `pv` is installed in all Docker images, not required on host
- Operations execute inside containers to ensure tool availability

### Character Set Handling
- MariaDB uses `utf8mb4_unicode_ci` by default
- PostgreSQL configured with UTF8 encoding
- Character set configurations are environment variables

### Backup/Restore Features
- Automatic DEFINER removal for MariaDB restores (development environment)
- Support for compressed backups (gzip)
- External backup file import capability
- Timestamped backup folders with metadata

### Language Considerations
- Primary documentation and user messages are in Korean
- Use Korean for user-facing messages when interacting with Korean speakers
- Technical logs and error messages can remain in English

## Common Troubleshooting

### Container Won't Start
- Check if ports are already in use
- Verify Docker daemon is running
- Ensure sufficient disk space and memory

### Tibero Specific Issues
- Requires manual initialization after first start
- License file must be present at `tibero/license/license.xml`
- Uses proprietary tbexport/tbimport tools for backup/restore

### Progress Not Showing
- Progress indicators run inside containers
- For real-time monitoring, use `docker logs -f {container-name}` in another terminal

## Rules
- 한국어로 대화 할 것. ( 주석 / 로그 메세지 포함 )