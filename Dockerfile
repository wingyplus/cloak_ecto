FROM hexpm/elixir:1.20.5-erlang-29.2-alpine-3.24.4

RUN apk --update add postgresql-client
RUN apk add git
RUN apk add bash

RUN mix local.hex --force
RUN mix local.rebar --force

WORKDIR /app
