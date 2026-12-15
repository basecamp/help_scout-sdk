### next (unreleased)

Security:

* Requests to a server-supplied link (`Mailbox#fields`, `Conversation#update`,
  `#update_tags`, `Customer#update_email`) use only the link's path, joined to
  the API base, and `HelpScout::API` refuses any request that would resolve off
  the API origin, so the bearer token is never sent to another host.
* Requires Faraday 2.15.0 or later: past GHSA-33mh-2634-fwr2,
  GHSA-5rv5-xj5j-3484 and GHSA-98m9-hrrm-r99r (fixed by 2.14.3), and the
  first release whose JSON middleware works with json 3.
* IDs interpolated into request paths are percent-encoded as one segment;
  `.`, `..` and empty IDs raise `ArgumentError`.
* The default token cache key is scoped to the app id and API base URL. A
  previously cached token under `help_scout_token_cache` is no longer read.
* Error messages built from response bodies are cut to 500 bytes, with the
  current access token and app secret redacted. A non-JSON error body no
  longer raises `NoMethodError`.
* `AccessToken#inspect` no longer shows the token.

## 3.0.0 / 2024-03-14

Breaking Changes:

* Upgrades Faraday dependency to 2.9 which makes it compatible with Ruby 3.x
  However, Faraday does not support Ruby 2.x on this version.
    ([#30](https://github.com/taxjar/help_scout-sdk/pull/30))

### 2.0.1 / 2020-12-15

Enhancements:

* Adds support for passing params to `list` requests (Jorge Manrubia, [#19](https://github.com/taxjar/help_scout-sdk/pull/19))
* Adds support for updating customer emails (Jorge Manrubia, [#19](https://github.com/taxjar/help_scout-sdk/pull/19)) 

### 2.0.0 / 2019-07-19

Breaking Changes:

* Removes HelpScout::Configuration#access_token and writer to avoid multiple sources
  of truth for access token values ([#14](https://github.com/taxjar/help_scout-sdk/pull/14))

Enhancements:

* Adds support for `HelpScout::Thread.create`, `HelpScout::Thread.get`, and
  `HelpScout::Thread#update` (Justin White, [#13](https://github.com/taxjar/help_scout-sdk/pull/13))

### 1.1.0 / 2019-06-20

### 1.0.2 / 2019-06-07

### 1.0.1 / 2019-06-07

### 1.0.0 / 2019-06-05

Breaking Changes:

* Drops support for the Mailbox 1.0 API ([#2](https://github.com/taxjar/help_scout-sdk/pull/2))

Enhancements:

* Updated to support the Mailbox 2.0 API ([#2](https://github.com/taxjar/help_scout-sdk/pull/2))
