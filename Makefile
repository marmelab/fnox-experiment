.PHONY: help start start-proxy stop-proxy partner-api install-vault-tools vault-check demo demo-vault demo-vault-off test

# Step 4: the tokens still come from Bitwarden through fnox, and bin/vault.sh still locks the vault
# right after each read. On top of that, a fnox proxy can hold the runtime token.
#   start-proxy        DEMO_ECHO_TOKEN, a fake value kept by the proxy until stop-proxy
#   start              nothing from Bitwarden: a placeholder while the proxy runs, no token otherwise
#   SECRETS=1 start    PARTNER_API_TOKEN, the real one, in the environment of the app

# Behind the proxy the partner is played by a public echo service: the proxy only talks HTTPS to
# public hosts, and the fake partner API is plain HTTP on localhost. That service is a third party,
# so the proxy sends it a demo value, never the real PARTNER_API_TOKEN.
PROXY_PARTNER_API_URL := https://httpbin.org/anything

help: ## Display available commands
	@grep -h "##" $(MAKEFILE_LIST) | grep -v grep | awk 'BEGIN {FS = ":.*?## "}; {printf "%-22s %s\n", $$1, $$2}'

partner-api: ## Start the fake partner API (port 4000)
	node src/fake-partner-api.js

start: ## Start the app (port 3000), behind the proxy when it runs. SECRETS=1 loads the real token
ifeq ($(SECRETS),1)
	@./bin/vault.sh run PARTNER_API_TOKEN -- node src/app.js
else
	@./bin/vault.sh proxied PARTNER_API_URL=$(PROXY_PARTNER_API_URL) -- node src/app.js
endif

start-proxy: ## Start the fnox proxy that holds the demo token (asks for the master password)
	@./bin/vault.sh proxy-start

stop-proxy: ## Stop the fnox proxy
	@./bin/vault.sh proxy-stop

install-vault-tools: ## Install pinned, checksum-verified fnox and Bitwarden CLI binaries
	./bin/install-vault-tools.sh

vault-check: ## Say what is missing to read the secrets from Bitwarden, and how to fix it
	@./bin/vault.sh check

demo-vault: ## Demo mode: made-up values and a fake bw (password: demo), no Bitwarden account needed
	@./bin/demo-vault.sh on

demo-vault-off: ## Leave demo mode: the secrets come from Bitwarden again
	@./bin/demo-vault.sh off

demo: ## Show where PARTNER_API_TOKEN can be read from right now (prints 4 characters at most)
	@./bin/demo.sh

test: ## Test bin/vault.sh against stub bw and fnox binaries (no real vault involved)
	./test/vault.test.sh
