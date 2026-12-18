# Builds the server and every client from source.
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
ARG VERSION=1.0.0.0
RUN apt-get update && apt-get install -y --no-install-recommends nodejs zip && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN bash branding/render-static.sh
RUN bash deploy/publish-clients.sh "$VERSION" /out/content
# The TypeScript output is only picked up by publish if a build has already produced it.
RUN dotnet build Server -c Release "-p:Version=$VERSION" \
 && dotnet publish Server -c Release "-p:Version=$VERSION" -o /out/server

FROM mcr.microsoft.com/dotnet/aspnet:10.0
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /out/server .
COPY --from=build /out/content wwwroot/Content
COPY LICENSE .
RUN mkdir -p AppData && chown "$APP_UID" AppData
USER $APP_UID
VOLUME /app/AppData
ENV ASPNETCORE_HTTP_PORTS=5000
EXPOSE 5000
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD curl -fsS http://127.0.0.1:5000/api/healthcheck || exit 1
ENTRYPOINT ["dotnet", "RemoteServer.dll"]
