# Stage Manager for KDE Plasma 6

.PHONY: all test check nested nested-desktop nested-overlap nested-minimize nested-merge nested-group nested-2outputs install uninstall clean

all: check test

# Static checks: QML syntax, KConfig XML, JSON metadata.
check:
	qmllint package/contents/ui/*.qml
	xmllint --noout package/contents/config/main.xml package/contents/ui/config.ui
	python3 -m json.tool package/metadata.json > /dev/null
	@echo "check: OK"

# Unit tests for package/contents/code/stagecore.mjs (needs qml6 / Qt 6).
test:
	QT_QPA_PLATFORM=offscreen qml6 tests/run-tests.qml

# Behaviour tests in an isolated nested kwin_wayland (never touches the live session).
nested:
	tools/nested-session.sh --virtual

nested-desktop:
	STRATEGY=desktop tools/nested-session.sh --virtual

nested-overlap:
	OVERLAP=1 tools/nested-session.sh --virtual

nested-minimize:
	MINIMIZE=1 tools/nested-session.sh --virtual

nested-merge:
	MERGE=1 tools/nested-session.sh --virtual
	MERGE=1 STRATEGY=desktop tools/nested-session.sh --virtual

nested-group:
	GROUP=1 tools/nested-session.sh --virtual
	GROUP=1 STRATEGY=desktop tools/nested-session.sh --virtual

nested-2outputs:
	OUTPUTS=2 tools/nested-session.sh --virtual

install:
	scripts/install.sh

uninstall:
	scripts/uninstall.sh

clean:
	rm -f /tmp/opencode/ksm-*.log
