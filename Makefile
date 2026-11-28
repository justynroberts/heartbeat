.PHONY: help test lint render

help: ## Show targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

test: ## Offline tests (CLI against a mock server, installer rendering)
	@tests/run.sh

lint: ## shellcheck the scripts and parse every YAML file
	@shellcheck bin/heartbeat scripts/install.sh tests/run.sh
	@for f in jobs/*.yaml examples/*.yml; do ruby -ryaml -e 'YAML.load_file(ARGV[0])' $$f && echo "yaml ok  $$f" || exit 1; done

render: ## Write job files for NAMES="a b c" into build/
	@scripts/install.sh --render-only build $(NAMES)
