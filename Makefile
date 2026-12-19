PREFIX ?= /usr
DESTDIR ?=

.PHONY: test install uninstall

test:
	tests/run.sh

install:
	install -Dm755 hyprmic "$(DESTDIR)$(PREFIX)/bin/hyprmic"
	install -dm755 "$(DESTDIR)$(PREFIX)/share/hyprmic/presets"
	install -m644 presets/*.json "$(DESTDIR)$(PREFIX)/share/hyprmic/presets/"
	install -Dm644 LICENSE "$(DESTDIR)$(PREFIX)/share/licenses/hyprmic/LICENSE"

uninstall:
	rm -f "$(DESTDIR)$(PREFIX)/bin/hyprmic"
	rm -rf "$(DESTDIR)$(PREFIX)/share/hyprmic"
