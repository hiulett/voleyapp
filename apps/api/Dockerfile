# syntax=docker/dockerfile:1
# Imagen única con la API y el Worker de VoleyApp.
# - Aplicación `api` (Coolify): usa el ENTRYPOINT por defecto (VoleyApp.Api.dll, puerto 8080).
# - Aplicación `worker` (Coolify): mismo imagen, comando `dotnet /app/worker/VoleyApp.Worker.dll`.

FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY global.json ./
COPY src/VoleyApp.Domain/VoleyApp.Domain.csproj src/VoleyApp.Domain/
COPY src/VoleyApp.Application/VoleyApp.Application.csproj src/VoleyApp.Application/
COPY src/VoleyApp.Infrastructure/VoleyApp.Infrastructure.csproj src/VoleyApp.Infrastructure/
COPY src/VoleyApp.Api/VoleyApp.Api.csproj src/VoleyApp.Api/
COPY src/VoleyApp.Worker/VoleyApp.Worker.csproj src/VoleyApp.Worker/

RUN dotnet restore src/VoleyApp.Api/VoleyApp.Api.csproj \
 && dotnet restore src/VoleyApp.Worker/VoleyApp.Worker.csproj

COPY src/ src/

RUN dotnet publish src/VoleyApp.Api/VoleyApp.Api.csproj -c Release -o /out/api --no-restore /p:UseAppHost=false \
 && dotnet publish src/VoleyApp.Worker/VoleyApp.Worker.csproj -c Release -o /out/worker --no-restore /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app

# curl para el healthcheck de Coolify/Traefik y para diagnóstico dentro del contenedor.
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl \
 && rm -rf /var/lib/apt/lists/*

ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    DOTNET_EnableDiagnostics=0

COPY --from=build /out/api /app/api
COPY --from=build /out/worker /app/worker

USER $APP_UID
EXPOSE 8080

WORKDIR /app/api
ENTRYPOINT ["dotnet", "VoleyApp.Api.dll"]
