# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

gem 'graphql', '~> 2.0.0'
# graphql 2.0 passes `quirks_mode:` to JSON.generate, which json 3 removed.
gem 'json', '< 3'

group :lint do
  gem 'rubocop', '~> 1.93'
  gem 'rubocop-rspec'
end
