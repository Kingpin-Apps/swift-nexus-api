build:
    swift build

clean:
    swift package clean

test:
    swift test

# Read-only smoke tests against the live API; keys come from 1Password
live-test:
    op run --env-file ~/.secrets.env -- env NEXUS_LIVE_TESTS=1 swift test --filter Live

# Rebuild the bundled spec from scripts/upstream-openapi.json with the local fixes
fix-spec:
    python3 scripts/fix-openapi.py

release:
    swift build -c release

# Update changelog
changelog:
    cz ch

# Bump version according to changelog
bump: changelog
    cz bump
