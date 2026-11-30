# Resolved dependency inventory

`Gemfile.lock` records the repository's MRI Ruby 3.4 development/test resolution, including indirect gems. The Gemfile uses HTTPS and sets a minimum patched `json` version. Development uses ActiveSupport 8.1, which needs Ruby 3.2 or later. The published gemspec requirements and supported Ruby versions are unchanged.

Use the repository's `.ruby-version` and Bundler 2.6.9. Reproduce with `bundle install` and validate with `bundle exec rake`. Refresh deliberately with `bundle update`, review changes, and commit the lock. Validate the hosted Linux run before acceptance.

The gem has no external runtime dependencies. Development dependencies vary by Ruby version/platform; this lock is not proof of all historical Ruby versions or JRuby coverage. In particular, the gemspec omits `oj` on JRuby. Do not raise the SDK Ruby minimum to accommodate development tools.

After merge, verify concrete and transitive gem versions in GitHub. Existing alerts remain visible. Roll back by reverting the lock and ignore-rule changes; retain HTTPS.
