NVIM_BIN ?= nvim
AGG ?= agg
.PHONY: test demo

test:
	NVIM_BIN=$(NVIM_BIN) ./test.sh

# Re-record demo/argonaut.cast (needs Python's pyte) and render the README's
# GIF from it with agg (https://github.com/asciinema/agg).
demo:
	NVIM_BIN=$(NVIM_BIN) python3 demo/record.py
	$(AGG) demo/argonaut.cast img/argonaut.gif
