.PHONY: help start partner-api

# Step 2: the tokens come from Bitwarden through fnox. Nothing is left in .env.local.
# Each target asks fnox for the one secret it needs.
# Requires an unlocked vault in this shell: export BW_SESSION="$(bw unlock --raw)"

help: ## Display available commands
	@grep -h "##" $(MAKEFILE_LIST) | grep -v grep | awk 'BEGIN {FS = ":.*?## "}; {printf "%-22s %s\n", $$1, $$2}'

partner-api: ## Start the fake partner API (port 4000)
	node src/fake-partner-api.js

start: ## Start the app (port 3000)
	fnox exec --only PARTNER_API_TOKEN -- node src/app.js

