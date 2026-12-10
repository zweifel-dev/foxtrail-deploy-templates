# Every target runs a script under scripts/. Docker is the only thing to
# install (the kind smoke test also downloads kind and kubectl, checked
# against the sums in tools.versions). On Windows, run make in WSL 2 with
# Docker Desktop's WSL integration on.

SHELL := /usr/bin/env bash
FOXTRAIL_SRC ?= ../foxtrail
export FOXTRAIL_SRC

.PHONY: help check smoke-compose smoke-kind fmt

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-14s %s\n", $$1, $$2}'

check: ## Run every static check (lint, render, schemas, Terraform, Compose, Collector, hygiene)
	@scripts/check.sh

smoke-compose: ## Build the image from FOXTRAIL_SRC and run the Compose trial on localhost
	@scripts/smoke-compose.sh

smoke-kind: ## Install the chart in a kind cluster with the image from FOXTRAIL_SRC
	@scripts/smoke-kind.sh

fmt: ## Format the Terraform files in place
	@source scripts/lib.sh && cd terraform && run_tool TERRAFORM fmt -recursive
