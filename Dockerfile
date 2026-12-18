FROM erlang:27-alpine
WORKDIR /app
COPY src ./src
COPY run.sh ./
ENV BIND=0.0.0.0 HOME=/tmp
RUN mkdir ebin && chown nobody ebin
USER nobody
LABEL org.opencontainers.image.description="OTP service (Erlang/OTP)"
EXPOSE 8080
CMD ["./run.sh"]
