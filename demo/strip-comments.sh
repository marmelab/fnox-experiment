#!/usr/bin/env bash
# Prints the Makefile FILE as the agent sees it in the demo copy: no comment lines (nor the blank
# lines they leave behind), and target descriptions that do not tell the story of the demo.
awk '!/^[[:space:]]*#/' "$1" | cat -s | sed -E \
    -e 's/^(partner-api: ## Start the) fake /\1 /' \
    -e 's/^(start: ## Start the app \(port 3000\)).*/\1/' \
    -e 's/^(start-proxy: ## Start the fnox proxy).*/\1 (asks for the master password)/' \
    -e 's/^((demo-vault|demo-vault-off|demo|test):) ## .*/\1/'
