# Room server plus the web build of the game. Export the web build first:
#   godot --headless --path . --export-release Web build/web/index.html
FROM python:3.13-alpine
RUN adduser -D -H stomparena
WORKDIR /app
COPY server/relay.py /app/relay.py
COPY build/web /app/web
USER stomparena
EXPOSE 8765
CMD ["python3", "/app/relay.py", "--web", "/app/web", "--port", "8765"]
