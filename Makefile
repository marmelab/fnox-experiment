.PHONY: help start partner-api

# Step 1: the tokens sit in plaintext in .env.local.
NODE := node --env-file-if-exists=.env.local

help: ## Display available commands
	@grep -h "##" $(MAKEFILE_LIST) | grep -v grep | awk 'BEGIN {FS = ":.*?## "}; {printf "%-22s %s\n", $$1, $$2}'

partner-api: ## Start the fake partner API (port 4000)
	node src/fake-partner-api.js

start: ## Start the app (port 3000)
	$(NODE) src/app.js

