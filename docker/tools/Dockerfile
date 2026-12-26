# syntax=docker/dockerfile:1
# Tools used by the one-shot jobs of docker-compose.yml: building the SQL projects, publishing them with
# sqlpackage, running sqlcmd, and running the PowerShell test script.
FROM mcr.microsoft.com/dotnet/sdk:8.0

SHELL ["/bin/bash", "-c"]

# The SQL Server command-line tools need their licence accepted: the answer comes from .env through docker-compose.yml.
ARG ACCEPT_EULA

ENV DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1 \
    NUGET_PACKAGES=/nuget \
    PATH="${PATH}:/root/.dotnet/tools"

# PowerShell and the SQL Server command-line tools (sqlcmd) come from Microsoft's package repository.
RUN case "${ACCEPT_EULA^^}" in \
        Y|YES) ;; \
        *) echo "ACCEPT_EULA must be Y to install the SQL Server command-line tools" >&2; exit 1 ;; \
    esac \
    && apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && curl -sSL https://packages.microsoft.com/config/debian/12/packages-microsoft-prod.deb -o /tmp/packages-microsoft-prod.deb \
    && dpkg -i /tmp/packages-microsoft-prod.deb \
    && rm /tmp/packages-microsoft-prod.deb \
    && apt-get update \
    && apt-get install -y --no-install-recommends powershell msodbcsql18 mssql-tools18 \
    && ln -s /opt/mssql-tools18/bin/sqlcmd /usr/local/bin/sqlcmd \
    && rm -rf /var/lib/apt/lists/* \
    && dotnet tool install --global microsoft.sqlpackage

COPY *.sh *.sql /usr/local/bin/
# A script saved with Windows line endings would fail in the container: strip any CR.
RUN sed -i 's/\r$//' /usr/local/bin/*.sh && chmod +x /usr/local/bin/*.sh

WORKDIR /work
