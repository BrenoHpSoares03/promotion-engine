FROM ruby:4.0.10-slim AS base
WORKDIR /app
ENV RAILS_ENV=production BUNDLE_DEPLOYMENT=1 BUNDLE_WITHOUT=development:test:e2e BUNDLE_PATH=/gems HOME=/tmp

FROM base AS build
RUN apt-get update && apt-get install --yes --no-install-recommends build-essential libpq-dev libyaml-dev pkg-config
COPY .ruby-version Gemfile Gemfile.lock ./
RUN bundle install --jobs 4 && rm -rf /gems/ruby/*/cache
COPY . .
RUN SECRET_KEY_BASE_DUMMY=1 bundle exec rails assets:precompile

FROM base
RUN apt-get update && apt-get install --yes --no-install-recommends libpq5 libyaml-0-2 curl \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --uid 1000 --no-create-home app
COPY --from=build /gems /gems
COPY --from=build /app /app
RUN mkdir -p tmp log && chown app tmp log
# The file system can be read-only, except for these.
VOLUME ["/tmp", "/app/tmp"]
# By number, so that Kubernetes and ECS can tell that it is not root.
USER 1000
EXPOSE 3000
CMD ["bundle", "exec", "puma", "--config", "config/puma.rb"]
