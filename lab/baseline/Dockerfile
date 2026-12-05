# Added in this repository: image for running the baseline with docker-compose.
FROM ruby:4.0.10

WORKDIR /app
ENV BUNDLE_FROZEN=true

COPY Gemfile Gemfile.lock ./
RUN bundle install --jobs 4

COPY . .
