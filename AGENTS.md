# AGENTS.md

This file provides guidance to WARP (warp.dev) when working with code in this repository.

## Project Overview

GithubAnalyzer is a Rails 8.1 application using Ruby 4.0.1 with PostgreSQL database. It uses Hotwire (Turbo + Stimulus) for frontend interactivity and Propshaft for asset pipeline.

## Development Commands

```bash
# Setup (install dependencies, prepare database)
bin/setup

# Start development server
bin/dev

# Run all CI checks locally
bin/ci
```

## Testing

Uses Rails built-in Minitest framework with parallel test execution.

```bash
# Run all unit/integration tests
bin/rails test

# Run a single test file
bin/rails test test/models/example_test.rb

# Run a specific test by line number
bin/rails test test/models/example_test.rb:10

# Run system tests (Capybara + Selenium)
bin/rails test:system

# Prepare test database
bin/rails db:test:prepare
```

## Linting & Security

```bash
# Run RuboCop (uses rubocop-rails-omakase style)
bin/rubocop

# Auto-fix RuboCop offenses
bin/rubocop -a

# Security scan for Rails vulnerabilities
bin/brakeman --no-pager

# Audit gems for known vulnerabilities
bin/bundler-audit

# Audit JavaScript dependencies
bin/importmap audit
```

## Architecture Notes

- **Background Jobs**: Uses Solid Queue with PostgreSQL-backed queue storage
- **Caching**: Uses Solid Cache with PostgreSQL-backed cache storage
- **WebSockets**: Uses Solid Cable with PostgreSQL-backed pub/sub
- **Deployment**: Configured for Docker/Kamal deployment (`config/deploy.yml`)
- **Database**: PostgreSQL for all environments
