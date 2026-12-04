ARG RUBY_VERSION
FROM ruby:${RUBY_VERSION}-bookworm AS ruby

COPY .github/.ruby-version .github/Gemfile .github/Gemfile.lock /tmp/gems/

RUN BUNDLE_FROZEN=true BUNDLE_GEMFILE=/tmp/gems/Gemfile bundle install

FROM golang:1.27.4-bookworm

# hadolint ignore=DL3027
RUN apt-get update \
  && apt install apt-transport-https build-essential curl gnupg2 jq libffi8 libgmp10 libssl3 libyaml-0-2 lintian rsync zlib1g -qy \
  && git clone https://github.com/bats-core/bats-core.git /tmp/bats-core \
  && /tmp/bats-core/install.sh /usr/local \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

COPY --from=ruby /usr/local/ /usr/local/

ENV GEM_HOME=/usr/local/bundle
ENV PATH=/usr/local/bundle/bin:$PATH

WORKDIR /src
