.PHONY: build run install setup test clean

build:
	./bundle.sh

run: build
	open .build/Broder.app

install: build
	ditto .build/Broder.app "$(HOME)/Applications/Broder.app"

setup: install
	open "$(HOME)/Applications/Broder.app"

test:
	swift run broder-tests

clean:
	swift package clean
