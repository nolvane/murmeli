.PHONY: app tools install run test check icon clean

# Build build/Murmeli.app
app:
	TOOLS=0 ./scripts/build-app.sh

# Build build/tools/Murmeli.app, with the command-line tools (D-154)
tools:
	TOOLS=1 ./scripts/build-app.sh

# Build and copy to /Applications
install: app
	@pkill -x Murmeli 2>/dev/null || true
	rm -rf /Applications/Murmeli.app
	cp -R build/Murmeli.app /Applications/
	open /Applications/Murmeli.app

run: app
	@pkill -x Murmeli 2>/dev/null || true
	open build/Murmeli.app

test:
	swift test

# All checks a change must pass
check:
	./scripts/check.sh

# Regenerate Resources/AppIcon.icns
icon:
	./scripts/make-icon.sh

clean:
	rm -rf build .build
