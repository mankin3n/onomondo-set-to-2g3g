# Onomondo SIM Manager

A bash script for bulk management of Onomondo SIMs, with support for deactivation, network whitelist configuration, and reactivation.

## Overview

This script automates the process of managing multiple Onomondo SIMs through a complete lifecycle:

1. Fetch all SIMs from your Onomondo account
2. Deactivate all SIMs
3. Wait for SIMs to go offline
4. Apply network whitelist settings (optional, e.g., 2G/3G restriction)
5. Reactivate all SIMs

## Features

- Paginated SIM fetching (handles large accounts with 1000+ SIMs)
- Bulk operations with configurable chunk sizes
- Real-time status monitoring
- Detailed verbose logging with color-coded output
- Progress tracking for all operations
- Error handling and HTTP status code validation
- Configurable timeouts

## Quick Start

The fastest way to get started:

```bash
# 1. Set your API token as an environment variable
export ONOMONDO_API_TOKEN="your-api-token-here"

# 2. Run the script
./onomondo_sim_manager.sh
```

Or use command line arguments:
```bash
./onomondo_sim_manager.sh --token "your-token" --whitelist "2G3G-Only"
```

## Prerequisites

The following tools must be installed on your system:

- `bash` (version 4.0 or higher recommended)
- `curl` - for API requests
- `jq` - for JSON processing

### Installing Prerequisites

**macOS:**
```bash
brew install curl jq
```

**Ubuntu/Debian:**
```bash
sudo apt-get install curl jq
```

**RHEL/CentOS:**
```bash
sudo yum install curl jq
```

## Configuration

The script uses the following configurable parameters (editable in the script):

- `CHUNK_SIZE`: Number of SIMs to process per API request (default: 20)
- `TIMEOUT`: Maximum time to wait for SIMs to go offline in seconds (default: 300)
- `BASE_URL`: Onomondo API base URL (default: https://api.onomondo.com)

## Usage

### API Token

You can obtain your API token from the Onomondo dashboard. The token should have permissions to:
- Read SIM information
- Modify SIM activation status
- Update SIM network settings

### Providing Credentials

There are multiple ways to provide your API token (in priority order):

#### 1. Command Line Arguments (Recommended for scripts/automation)

```bash
./onomondo_sim_manager.sh --token "your-api-token-here"
# or short form
./onomondo_sim_manager.sh -t "your-api-token-here"

# With network whitelist
./onomondo_sim_manager.sh --token "your-token" --whitelist "2G3G-Only"
```

#### 2. Environment Variable (Recommended for security)

```bash
export ONOMONDO_API_TOKEN="your-api-token-here"
./onomondo_sim_manager.sh
```

To make it persistent, add to your `~/.bashrc` or `~/.zshrc`:
```bash
echo 'export ONOMONDO_API_TOKEN="your-api-token-here"' >> ~/.bashrc
```

#### 3. Config File (Recommended for convenience)

Copy the example config file and fill in your values:

```bash
cp .onomondo_config.example .onomondo_config
# Edit .onomondo_config with your API token
```

Or create a `.onomondo_config` file manually in your home directory or the script directory:

```bash
# ~/.onomondo_config or ./.onomondo_config
API_TOKEN="your-api-token-here"
NETWORK_WHITELIST="2G3G-Only"  # optional
```

Then run:
```bash
./onomondo_sim_manager.sh
```

**Security note:** Make sure to set proper permissions on the config file:
```bash
chmod 600 ~/.onomondo_config
# or
chmod 600 .onomondo_config
```

#### 4. Interactive Prompt (Fallback)

If no token is provided via the above methods, the script will prompt you:

```bash
./onomondo_sim_manager.sh
# Will prompt: "Enter your Onomondo API token:"
```

### Help Command

View all available options:

```bash
./onomondo_sim_manager.sh --help
```

### Network Whitelist

If you want to restrict SIMs to specific networks (e.g., 2G/3G only):
1. Create a network whitelist in your Onomondo dashboard
2. Add only the desired network carriers to the whitelist
3. Provide the whitelist name when prompted by the script

If you press Enter without providing a whitelist name, the script will skip network configuration.

## Output

The script provides detailed, color-coded output:

- Blue: Informational messages and progress updates
- Green: Success messages
- Yellow: Warnings
- Red: Errors

Each operation includes:
- API endpoint being called
- Request/response details
- Progress indicators
- HTTP status codes
- Detailed SIM information

## Example Workflow

```
============================================================
Onomondo SIM Management - Full Cycle
============================================================

STEP 1: FETCHING ALL SIMs FROM ACCOUNT
  → Found 50 SIMs total in account
  ✓ All SIMs fetched successfully

STEP 2: DEACTIVATING ALL SIMs
  → Processing in chunks of 20 SIMs per request
  ✓ All 50 SIM(s) deactivated successfully

STEP 3: WAITING FOR SIMs TO GO OFFLINE
  → Polling every 5 seconds...
  ✓ All SIMs are now offline after 45s

STEP 4: WAITING 10 SECONDS
  ✓ 10 second wait completed

STEP 5: UPDATING NETWORK SETTINGS
  → Setting network_whitelist to: 2G3G-Only
  ✓ All 50 SIM(s) updated with network whitelist

STEP 6: REACTIVATING ALL SIMs
  ✓ All 50 SIM(s) activated successfully

============================================================
Full Cycle Completed Successfully!
============================================================
```

## Error Handling

The script includes error handling for:
- Missing dependencies (curl, jq)
- API authentication failures
- HTTP errors
- Network timeouts
- Invalid responses

If errors occur during bulk operations, the script will continue processing remaining SIMs and report which operations failed.

## Limitations

- Requires active internet connection
- API rate limits may apply for very large accounts
- Timeout is fixed per polling cycle (not per SIM)

## Security

- API tokens entered via interactive prompt are not echoed to terminal
- If using config files, ensure proper file permissions (`chmod 600`)
- Environment variables are more secure than config files
- API tokens are only held in memory during script execution
- Add `.onomondo_config` to `.gitignore` to avoid committing credentials

## Troubleshooting

**Script fails with "command not found":**
- Install missing dependencies (curl or jq)

**API authentication errors:**
- Verify your API token is valid
- Check token permissions in Onomondo dashboard

**Timeout waiting for SIMs to go offline:**
- Increase the `TIMEOUT` value in the script
- Check if SIMs are actually connected to network

**Network whitelist not applied:**
- Verify the whitelist name exists in your Onomondo dashboard
- Check for typos in the whitelist name

## License

This is an independent tool for managing Onomondo SIMs and is not officially affiliated with Onomondo.

## Support

For issues related to:
- The script: Open an issue in this repository
- Onomondo API: Contact Onomondo support
- Network configuration: Consult Onomondo documentation
