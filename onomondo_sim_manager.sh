#!/bin/bash

# Onomondo SIM Management Script
# Deactivates all SIMs, waits for data return, applies network settings, and reactivates.

set -e

# Configuration
API_TOKEN=""
NETWORK_WHITELIST=""
BASE_URL="https://api.onomondo.com"
CHUNK_SIZE=20
TIMEOUT=300

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Functions
print_header() {
    echo -e "${BLUE}============================================================${NC}" >&2
    echo -e "${BLUE}$1${NC}" >&2
    echo -e "${BLUE}============================================================${NC}" >&2
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}" >&2
}

print_error() {
    echo -e "${RED}✗ $1${NC}" >&2
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}" >&2
}

print_info() {
    echo -e "${BLUE}ℹ $1${NC}" >&2
}

# Get all SIMs with pagination
get_all_sims() {
    print_info "Fetching all SIMs..."
    print_info "  → API Endpoint: ${BASE_URL}/sims"
    print_info "  → Using pagination with limit=1000 and next_page tokens"

    local all_sims="[]"
    local limit=1000
    local batch=1
    local next_page=""
    local total_fetched=0

    while true; do
        print_info "  [BATCH $batch] Requesting SIMs with limit=$limit"

        # Build URL with next_page if available
        local url="${BASE_URL}/sims?limit=${limit}"
        if [ -n "$next_page" ]; then
            url="${url}&next_page=${next_page}"
        fi

        local response=$(curl -s -X GET "$url" \
            -H "Authorization: ${API_TOKEN}" \
            -H "Accept: application/json")

        print_info "  [BATCH $batch] API Response received ($(echo "$response" | wc -c) bytes)"

        # Check for errors
        if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
            local error_msg=$(echo "$response" | jq -r '.error')
            print_error "API request failed: $error_msg"
            return 1
        fi

        # Extract SIMs array
        local sims=$(echo "$response" | jq '.sims // []')
        local count=$(echo "$sims" | jq 'length')

        total_fetched=$((total_fetched + count))

        print_info "  [BATCH $batch] Received $count SIMs in this batch (total so far: $total_fetched)"
        print_info "  [BATCH $batch] Extracting SIM IDs and details..."

        # Show details of SIMs in this batch
        if [ "$count" -gt 0 ]; then
            echo "$sims" | jq -r '.[] | "      - SIM ID: \(.id) | Label: \(.label // "N/A") | Activated: \(.activated) | Online: \(.online)"' | while read line; do
                print_info "$line"
            done
        fi

        # Merge SIMs
        all_sims=$(echo "$all_sims $sims" | jq -s 'add')

        print_success "  [BATCH $batch] Batch complete. Total SIMs fetched: $total_fetched"

        # Check if there are more pages
        local has_more=$(echo "$response" | jq -r '.pagination.has_more // false')
        next_page=$(echo "$response" | jq -r '.pagination.next_page // ""')

        if [ "$has_more" != "true" ] || [ -z "$next_page" ] || [ "$count" -eq 0 ]; then
            print_success "All SIMs fetched successfully ($total_fetched total)"
            break
        fi

        batch=$((batch + 1))
        print_info "  → Preparing next batch..."
    done

    echo "$all_sims"
}

# Deactivate SIMs
deactivate_sims() {
    local sims="$1"
    local count=$(echo "$sims" | jq 'length')
    
    if [ "$count" -eq 0 ]; then
        print_info "No SIMs to deactivate"
        return 0
    fi
    
    print_info "Starting deactivation process for $count SIM(s)..."
    print_info "  → API Endpoint: ${BASE_URL}/sims/bulk"
    print_info "  → Processing in chunks of $CHUNK_SIZE SIMs per request"
    print_info "  → Total API calls needed: $(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))"
    
    # Process in chunks of CHUNK_SIZE
    local i=0
    local chunk_num=1
    local total_chunks=$(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))
    
    while [ "$i" -lt "$count" ]; do
        local end=$((i + CHUNK_SIZE))
        if [ "$end" -gt "$count" ]; then
            end=$count
        fi
        
        local chunk_count=$((end - i))
        print_info "[CHUNK $chunk_num/$total_chunks] Processing SIMs $((i + 1))-$end (chunk size: $chunk_count)"
        
        local chunk=$(echo "$sims" | jq "[.[$i:$end][] | {id: .id, activated: false}]")
        print_info "[CHUNK $chunk_num/$total_chunks]   → Extracted SIM IDs:"
        echo "$chunk" | jq -r '.[] | .id' | while read sim_id; do
            print_info "      - $sim_id"
        done
        
        local payload=$(echo "{\"sims\": $chunk}")
        print_info "[CHUNK $chunk_num/$total_chunks]   → Sending PATCH request to API..."
        print_info "[CHUNK $chunk_num/$total_chunks]   → Payload size: $(echo "$payload" | wc -c) bytes"
        
        local response=$(curl -s -w "\n%{http_code}" -X PATCH \
            "${BASE_URL}/sims/bulk" \
            -H "Authorization: ${API_TOKEN}" \
            -H "Content-Type: application/json" \
            -H "Accept: application/json" \
            -d "$payload")
        
        local http_code=$(echo "$response" | tail -n1)
        local body=$(echo "$response" | sed '$d')
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → HTTP Status Code: $http_code"
        
        # Check for errors
        if [ "$http_code" != "200" ]; then
            print_error "Failed to deactivate SIMs (HTTP $http_code): $body"
            return 1
        fi
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → API Response received ($(echo "$body" | wc -c) bytes)"
        print_info "[CHUNK $chunk_num/$total_chunks]   → Response details:"
        # Parse NDJSON (newline-delimited JSON)
        echo "$body" | while IFS= read -r line; do
            if [ -n "$line" ]; then
                local sim_id=$(echo "$line" | jq -r '.id // "unknown"')
                local success=$(echo "$line" | jq -r '.success // false')
                print_info "        $sim_id: success=$success"
            fi
        done

        print_success "[CHUNK $chunk_num/$total_chunks] Successfully deactivated $chunk_count SIM(s)"
        
        i=$end
        chunk_num=$((chunk_num + 1))
    done
    
    print_success "All $count SIM(s) deactivated successfully"
    return 0
}

# Wait for SIMs to go offline
wait_for_data_return() {
    print_info "Initiating wait-for-data-return process..."
    print_info "  → Timeout configured: ${TIMEOUT}s"
    print_info "  → Poll interval: 5 seconds"
    print_info "  → This will periodically query all SIMs to check their online status"
    print_info "  → Waiting until all SIMs are offline or timeout is reached"
    
    local start_time=$(date +%s)
    local elapsed=0
    local poll_count=1
    
    while [ "$elapsed" -lt "$TIMEOUT" ]; do
        print_info "[POLL $poll_count] Elapsed time: ${elapsed}s / ${TIMEOUT}s"
        print_info "[POLL $poll_count]   → Fetching current SIM status..."
        
        local sims=$(get_all_sims)
        local online_count=$(echo "$sims" | jq '[.[] | select(.online == true)] | length')
        local offline_count=$(echo "$sims" | jq '[.[] | select(.online == false)] | length')
        local total_count=$(echo "$sims" | jq 'length')
        
        print_info "[POLL $poll_count]   → Status summary:"
        print_info "[POLL $poll_count]      • Online SIMs: $online_count"
        print_info "[POLL $poll_count]      • Offline SIMs: $offline_count"
        print_info "[POLL $poll_count]      • Total SIMs: $total_count"
        
        if [ "$online_count" -eq 0 ]; then
            print_success "All SIMs are now offline after ${elapsed}s"
            return 0
        fi
        
        # Show which SIMs are still online
        print_info "[POLL $poll_count]   → SIMs still online:"
        echo "$sims" | jq -r '.[] | select(.online == true) | "      - \(.id) (Label: \(.label // "N/A"))"' | while read line; do
            print_info "$line"
        done
        
        print_info "[POLL $poll_count]   → Waiting 5 seconds before next poll..."
        sleep 5
        elapsed=$(($(date +%s) - start_time))
        poll_count=$((poll_count + 1))
    done
    
    print_warning "Timeout reached (${TIMEOUT}s) while waiting for SIMs to go offline"
    print_info "Continuing with next step anyway..."
    return 0
}

# Set network to 2G/3G only
set_network_2g_3g() {
    local sims="$1"
    local network_whitelist="$2"
    local count=$(echo "$sims" | jq 'length')

    if [ "$count" -eq 0 ]; then
        print_info "No SIMs to update"
        return 0
    fi

    print_info "Starting 2G/3G restriction process..."
    print_info "  → Restricting SIMs to 2G/3G only (disabling 4G)"
    if [ -n "$network_whitelist" ]; then
        print_info "  → Also applying network whitelist: $network_whitelist"
    fi
    print_info "  → Number of SIMs to update: $count"
    print_info "  → API Endpoint: ${BASE_URL}/sims/bulk"
    print_info "  → Processing in chunks of $CHUNK_SIZE SIMs per request"
    print_info "  → Total API calls needed: $(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))"

    # Process in chunks of CHUNK_SIZE
    local i=0
    local chunk_num=1
    local total_chunks=$(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))

    while [ "$i" -lt "$count" ]; do
        local end=$((i + CHUNK_SIZE))
        if [ "$end" -gt "$count" ]; then
            end=$count
        fi

        local chunk_count=$((end - i))
        print_info "[CHUNK $chunk_num/$total_chunks] Processing SIMs $((i + 1))-$end (chunk size: $chunk_count)"

        # Build update object with technologies field and optional network_whitelist
        if [ -n "$network_whitelist" ]; then
            local chunk=$(echo "$sims" | jq "[.[$i:$end][] | {id: .id, network_whitelist: \"$network_whitelist\", technologies: {sms: true, \"2g_3g\": true, \"4g\": false}}]")
        else
            local chunk=$(echo "$sims" | jq '[.[$i:$end][] | {id: .id, technologies: {sms: true, "2g_3g": true, "4g": false}}]')
        fi

        print_info "[CHUNK $chunk_num/$total_chunks]   → Extracted SIM IDs:"
        echo "$chunk" | jq -r '.[] | .id' | while read sim_id; do
            print_info "      - $sim_id"
        done

        local payload=$(echo "{\"sims\": $chunk}")
        print_info "[CHUNK $chunk_num/$total_chunks]   → Sending PATCH request to API..."
        print_info "[CHUNK $chunk_num/$total_chunks]   → Payload size: $(echo "$payload" | wc -c) bytes"
        print_info "[CHUNK $chunk_num/$total_chunks]   → Setting technologies: 2G/3G=enabled, 4G=disabled"
        if [ -n "$network_whitelist" ]; then
            print_info "[CHUNK $chunk_num/$total_chunks]   → Setting network_whitelist to: $network_whitelist"
        fi
        
        local response=$(curl -s -w "\n%{http_code}" -X PATCH \
            "${BASE_URL}/sims/bulk" \
            -H "Authorization: ${API_TOKEN}" \
            -H "Content-Type: application/json" \
            -H "Accept: application/json" \
            -d "$payload")
        
        local http_code=$(echo "$response" | tail -n1)
        local body=$(echo "$response" | sed '$d')
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → HTTP Status Code: $http_code"
        
        # Check for errors
        if [ "$http_code" != "200" ]; then
            print_error "Failed to update network whitelist (HTTP $http_code): $body"
            return 1
        fi
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → API Response received ($(echo "$body" | wc -c) bytes)"
        print_info "[CHUNK $chunk_num/$total_chunks]   → Response details:"
        # Parse NDJSON (newline-delimited JSON)
        echo "$body" | while IFS= read -r line; do
            if [ -n "$line" ]; then
                local sim_id=$(echo "$line" | jq -r '.id // "unknown"')
                local success=$(echo "$line" | jq -r '.success // false')
                print_info "        $sim_id: success=$success"
            fi
        done

        print_success "[CHUNK $chunk_num/$total_chunks] Successfully restricted $chunk_count SIM(s) to 2G/3G"

        i=$end
        chunk_num=$((chunk_num + 1))
    done

    print_success "All $count SIM(s) restricted to 2G/3G only"
    if [ -n "$network_whitelist" ]; then
        print_success "Network whitelist '$network_whitelist' applied to all SIMs"
    fi
    return 0
}

# Activate SIMs
activate_sims() {
    local sims="$1"
    local count=$(echo "$sims" | jq 'length')
    
    if [ "$count" -eq 0 ]; then
        print_info "No SIMs to activate"
        return 0
    fi
    
    print_info "Starting activation process for $count SIM(s)..."
    print_info "  → API Endpoint: ${BASE_URL}/sims/bulk"
    print_info "  → Processing in chunks of $CHUNK_SIZE SIMs per request"
    print_info "  → Total API calls needed: $(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))"
    
    # Process in chunks of CHUNK_SIZE
    local i=0
    local chunk_num=1
    local total_chunks=$(((count + CHUNK_SIZE - 1) / CHUNK_SIZE))
    
    while [ "$i" -lt "$count" ]; do
        local end=$((i + CHUNK_SIZE))
        if [ "$end" -gt "$count" ]; then
            end=$count
        fi
        
        local chunk_count=$((end - i))
        print_info "[CHUNK $chunk_num/$total_chunks] Processing SIMs $((i + 1))-$end (chunk size: $chunk_count)"
        
        local chunk=$(echo "$sims" | jq "[.[$i:$end][] | {id: .id, activated: true}]")
        print_info "[CHUNK $chunk_num/$total_chunks]   → Extracted SIM IDs:"
        echo "$chunk" | jq -r '.[] | .id' | while read sim_id; do
            print_info "      - $sim_id"
        done
        
        local payload=$(echo "{\"sims\": $chunk}")
        print_info "[CHUNK $chunk_num/$total_chunks]   → Sending PATCH request to API..."
        print_info "[CHUNK $chunk_num/$total_chunks]   → Payload size: $(echo "$payload" | wc -c) bytes"
        
        local response=$(curl -s -w "\n%{http_code}" -X PATCH \
            "${BASE_URL}/sims/bulk" \
            -H "Authorization: ${API_TOKEN}" \
            -H "Content-Type: application/json" \
            -H "Accept: application/json" \
            -d "$payload")
        
        local http_code=$(echo "$response" | tail -n1)
        local body=$(echo "$response" | sed '$d')
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → HTTP Status Code: $http_code"
        
        # Check for errors
        if [ "$http_code" != "200" ]; then
            print_error "Failed to activate SIMs (HTTP $http_code): $body"
            return 1
        fi
        
        print_info "[CHUNK $chunk_num/$total_chunks]   → API Response received ($(echo "$body" | wc -c) bytes)"
        print_info "[CHUNK $chunk_num/$total_chunks]   → Response details:"
        # Parse NDJSON (newline-delimited JSON)
        echo "$body" | while IFS= read -r line; do
            if [ -n "$line" ]; then
                local sim_id=$(echo "$line" | jq -r '.id // "unknown"')
                local success=$(echo "$line" | jq -r '.success // false')
                print_info "        $sim_id: success=$success"
            fi
        done

        print_success "[CHUNK $chunk_num/$total_chunks] Successfully activated $chunk_count SIM(s)"
        
        i=$end
        chunk_num=$((chunk_num + 1))
    done
    
    print_success "All $count SIM(s) activated successfully"
    return 0
}

# Main execution
main() {
    print_header "Onomondo SIM Management - Full Cycle"

    # Get API token from various sources (priority order):
    # 1. Command line argument (--token or -t)
    # 2. Environment variable (ONOMONDO_API_TOKEN)
    # 3. .env file
    # 4. Config file (.onomondo_config)
    # 5. Interactive prompt

    if [ -z "$API_TOKEN" ]; then
        # Check for environment variable
        if [ -n "$ONOMONDO_API_TOKEN" ]; then
            API_TOKEN="$ONOMONDO_API_TOKEN"
            print_success "API token loaded from environment variable"
        # Check for .env file in current directory
        elif [ -f ".env" ]; then
            source ".env"
            if [ -n "$API_TOKEN" ] || [ -n "$ONOMONDO_API_TOKEN" ]; then
                # Support both API_TOKEN and ONOMONDO_API_TOKEN in .env
                if [ -z "$API_TOKEN" ] && [ -n "$ONOMONDO_API_TOKEN" ]; then
                    API_TOKEN="$ONOMONDO_API_TOKEN"
                fi
                print_success "API token loaded from .env file"
            fi
        # Check for config file in current directory
        elif [ -f ".onomondo_config" ]; then
            source ".onomondo_config"
            if [ -n "$API_TOKEN" ]; then
                print_success "API token loaded from .onomondo_config"
            fi
        # Check for config file in home directory
        elif [ -f "$HOME/.onomondo_config" ]; then
            source "$HOME/.onomondo_config"
            if [ -n "$API_TOKEN" ]; then
                print_success "API token loaded from ~/.onomondo_config"
            fi
        fi
    fi

    # If still no token, prompt interactively
    if [ -z "$API_TOKEN" ]; then
        read -sp "Enter your Onomondo API token: " API_TOKEN
        echo ""
        print_success "API token received"
    fi

    # Validate token is not empty
    if [ -z "$API_TOKEN" ]; then
        print_error "API token is required. Exiting."
        return 1
    fi

    # Get optional network whitelist (from env var, .env, config, or prompt)
    if [ -z "$NETWORK_WHITELIST" ]; then
        # Check for .env file if we haven't already loaded it
        if [ -f ".env" ] && [ -z "$NETWORK_WHITELIST" ]; then
            source ".env"
        fi
        # If still no whitelist, check config files
        if [ -z "$NETWORK_WHITELIST" ] && [ -f ".onomondo_config" ]; then
            source ".onomondo_config"
        fi
        if [ -z "$NETWORK_WHITELIST" ] && [ -f "$HOME/.onomondo_config" ]; then
            source "$HOME/.onomondo_config"
        fi
    fi

    # If still no whitelist after checking all sources, prompt interactively
    if [ -z "$NETWORK_WHITELIST" ]; then
        echo ""
        read -p "Enter network whitelist name (optional - press Enter to skip): " NETWORK_WHITELIST
    fi

    print_info "Configuration:"
    if [ -n "$NETWORK_WHITELIST" ]; then
        print_success "  → Network whitelist: $NETWORK_WHITELIST"
    else
        print_info "  → Network whitelist: Not specified (will not be changed)"
    fi
    print_success "  → Technology restriction: 2G/3G only (4G will be disabled)"
    
    # Step 1: Get all SIMs
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 1: FETCHING ALL SIMs FROM ACCOUNT"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    local all_sims=$(get_all_sims)
    local sim_count=$(echo "$all_sims" | jq 'length')
    
    if [ "$sim_count" -eq 0 ]; then
        print_error "No SIMs found in account. Exiting."
        return 1
    fi
    
    # Step 2: Deactivate all SIMs
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 2: DEACTIVATING ALL SIMs"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    if ! deactivate_sims "$all_sims"; then
        print_warning "Some SIMs failed to deactivate"
    fi
    
    # Step 3: Wait for SIMs to return data/go offline
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 3: WAITING FOR SIMs TO GO OFFLINE"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    wait_for_data_return
    
    # Step 4: Wait 10 seconds as requested
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 4: WAITING 10 SECONDS (as per requirements)"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    print_info "Countdown to next operation:"
    for i in {10..1}; do
        printf "  %2d seconds remaining...\r" "$i"
        sleep 1
    done
    echo "                                    "
    print_success "10 second wait completed"
    
    # Step 5: Restrict to 2G/3G and apply network whitelist
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 5: RESTRICTING TO 2G/3G NETWORKS"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    if ! set_network_2g_3g "$all_sims" "$NETWORK_WHITELIST"; then
        print_warning "Some SIMs failed to update network settings"
    fi
    
    # Step 6: Activate all SIMs
    print_info ""
    print_info "═════════════════════════════════════════════════════════════"
    print_info "STEP 6: REACTIVATING ALL SIMs"
    print_info "═════════════════════════════════════════════════════════════"
    echo ""
    if ! activate_sims "$all_sims"; then
        print_warning "Some SIMs failed to activate"
    fi
    
    echo ""
    print_header "Full Cycle Completed Successfully!"
    print_success "All operations finished"
    print_info "Summary:"
    print_info "  • Total SIMs processed: $sim_count"
    print_info "  • Status: Deactivated → Monitored → Configured → Reactivated"
    
    return 0
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -t|--token)
                API_TOKEN="$2"
                shift 2
                ;;
            -w|--whitelist)
                NETWORK_WHITELIST="$2"
                shift 2
                ;;
            -h|--help)
                echo "Usage: $0 [OPTIONS]"
                echo ""
                echo "Options:"
                echo "  -t, --token TOKEN        Onomondo API token"
                echo "  -w, --whitelist NAME     Network whitelist name for 2G/3G restriction"
                echo "  -h, --help               Show this help message"
                echo ""
                echo "Alternative methods to provide credentials:"
                echo "  1. Environment variable: export ONOMONDO_API_TOKEN='your-token'"
                echo "  2. .env file: Create .env with API_TOKEN='your-token'"
                echo "  3. Config file: Create .onomondo_config with API_TOKEN='your-token'"
                echo "  4. Interactive prompt (if no other method is used)"
                echo ""
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                echo "Use --help for usage information"
                exit 1
                ;;
        esac
    done
}

# Check for required tools
if ! command -v curl &> /dev/null; then
    print_error "curl is required but not installed. Please install curl."
    exit 1
fi

if ! command -v jq &> /dev/null; then
    print_error "jq is required but not installed. Please install jq."
    exit 1
fi

# Parse command line arguments
parse_args "$@"

# Run main function
main
