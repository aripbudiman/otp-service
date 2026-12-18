#!/bin/sh
set -e
cd "$(dirname "$0")"
mkdir -p ebin
erlc -Werror -o ebin src/*.erl
cp src/otp_service.app.src ebin/otp_service.app
exec erl -noshell -pa ebin -eval '{ok,_} = application:ensure_all_started(otp_service, permanent)'
