FROM mcr.microsoft.com/dotnet/sdk:11.0
WORKDIR /tests
COPY . .
RUN dotnet build -v quiet -o /out
CMD ["dotnet", "/out/tests.dll"]
