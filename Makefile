.PHONY: build run install setup test clean

build:
	./bundle.sh

run: build
	open "$(HOME)/Applications/Broder.app"

install: build

setup: install
	open "$(HOME)/Applications/Broder.app"

test:
	swift run fido-tests
	swift run broder-tests

clean:
	swift package clean
