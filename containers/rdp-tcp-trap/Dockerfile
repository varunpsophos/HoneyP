FROM python:3.12-alpine
WORKDIR /app
COPY server.py .
USER nobody
EXPOSE 3389
ENV TRAP_PORT=3389 TRAP_BIND=0.0.0.0
CMD ["python", "-u", "/app/server.py"]
