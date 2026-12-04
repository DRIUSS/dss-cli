FROM alpine:3.21
RUN apk add --no-cache tinyproxy
COPY tinyproxy.conf /etc/tinyproxy/tinyproxy.conf
COPY filter          /etc/tinyproxy/filter
USER tinyproxy:tinyproxy
EXPOSE 8888
# -d = foreground + лог в stdout (нужно для контейнера)
CMD ["tinyproxy", "-d", "-c", "/etc/tinyproxy/tinyproxy.conf"]
