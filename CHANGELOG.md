# Changelog

All notable changes to this project are listed here, one section per tagged release. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Repository structure for the four research themes, the postmortem dataset format, the experiment template, issue templates and the roadmap.
- `lab/baseline`: snapshot of brandur/rocket-rides-atomic at `94b370d` (MIT) as a reference system.
- Architecture decision records 0001–0003.

### Changed

- `lab/baseline` runs on Ruby 4.0.10 with current gems. Its lockfile was regenerated and `rackup` added so the API server can start under Sinatra 4 (#1).
- `lab/baseline` keeps upstream behavior under the new gems: Stripe SDK network retries are turned off (stripe-ruby 21 defaults to 2), and Sinatra 4's localhost-only host check is disabled (#1).
