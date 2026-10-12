.PHONY: build run install setup test clean

build:
	./bundle.sh

# Debug is the development loop: incremental compile, then open. Release stays on build/install.
run:
	TARGET=debug ./bundle.sh
	open "$(HOME)/Applications/Broder.app"

install: build

setup: install
	open "$(HOME)/Applications/Broder.app"

test:
	python3 Tests/BundleTests/test_bundle.py
	swift run fido-tests
	swift run broder-tests

clean:
	swift package clean
