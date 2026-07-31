FROM alpine:latest

RUN apk add --no-cache curl jq openssl

COPY bootstrap.sh /bootstrap.sh
RUN chmod +x /bootstrap.sh

ENTRYPOINT ["/bootstrap.sh"]
