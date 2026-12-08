.PHONY: help start partner-api install-vault-tools vault-check test

# Step 3: the tokens still come from Bitwarden through fnox, but no session key stays around.
# bin/vault.sh asks for the master password, reads what the target needs, locks the vault,
# and only then starts the command.
#   start              nothing from Bitwarden, the app boots without its token
#   SECRETS=1 start    PARTNER_API_TOKEN

help: ## Display available commands
	@grep -h "##" $(MAKEFILE_LIST) | grep -v grep | awk 'BEGIN {FS = ":.*?## "}; {printf "%-22s %s\n", $$1, $$2}'

partner-api: ## Start the fake partner API (port 4000)
	node src/fake-partner-api.js

start: ## Start the app (port 3000). SECRETS=1 make start enables the /catalog route
ifeq ($(SECRETS),1)
	@./bin/vault.sh run PARTNER_API_TOKEN -- node src/app.js
else
	node src/app.js
endif

install-vault-tools: ## Install pinned, checksum-verified fnox and Bitwarden CLI binaries
	./bin/install-vault-tools.sh

vault-check: ## Say what is missing to read the secrets from Bitwarden, and how to fix it
	@./bin/vault.sh check

test: ## Test bin/vault.sh against stub bw and fnox binaries (no real vault involved)
	./test/vault.test.sh
