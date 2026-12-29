{
  config,
  lib,
  ...
}: let
  name = "moneymatter";
  cfg = config.nps.stacks.${name};
  storage = "${config.nps.storageBaseDir}/${name}";

  category = "General";
  description = "Personal finance";
  displayName = "MoneyMatter";

  frontendPort = 8082;
  backendPort = 8081;
  backendUrl = "http://${name}-api:${toString backendPort}";
in {
  imports = import ../mkAliases.nix config lib name [
    name
    "${name}-api"
    "${name}-db"
    "${name}-redis"
    "currency-rates-api"
  ];

  options.nps.stacks.${name} = {
    enable = lib.mkEnableOption name;
    jwtSecretFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File containing the JWT secret (`APPLICATION_JWT_SECRET`).
        Generate with `openssl rand -base64 32`.
      '';
    };
    sessionIdSecretFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File containing the session ID secret (`APP_SESSION_ID_SECRET`).
        Generate with `openssl rand -base64 32`.
      '';
    };
    betterAuthSecretFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File containing the auth secret (`BETTER_AUTH_SECRET`).
        Generate with `openssl rand -base64 32`.
      '';
    };
    db.passwordFile = lib.mkOption {
      type = lib.types.path;
      description = "File containing the PostgreSQL password for MoneyMatter.";
    };
    adminUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["julrod"];
      description = ''
        MoneyMatter usernames that get the Admin tab (`ADMIN_USERS`). In the self-hosted build this tab
        only handles security price uploads; it does not manage other users.
      '';
    };
    oidc = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether to enable OpenID Connect login with Authelia. This registers an OIDC client in Authelia
          and sets `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` and `OIDC_PROVIDER_NAME`.

          Account linking by email is controlled by `oidc.trustEmail`, which is off by default.

          For details, see:

          - <https://github.com/letehaha/moneymatter/blob/main/self-hosting/docs/environment-reference.md>
          - <https://www.authelia.com/integration/openid-connect/clients/>
        '';
      };
      clientSecretFile = (import ../authelia/options.nix lib).clientSecretFile;
      clientSecretHash = (import ../authelia/options.nix lib).derivableClientSecretHash cfg.oidc.clientSecretFile;
      trustEmail = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether OIDC logins link to an existing MoneyMatter account with the same email (`OIDC_TRUST_EMAIL`).
          Only enable this when the identity provider verifies emails, as Authelia does for its own users.
          Otherwise a user who can set an arbitrary email could take over an existing account.
        '';
      };
      userGroup = lib.mkOption {
        type = lib.types.str;
        default = "${name}_user";
        description = "Users of this group can log in. The group is created in LLDAP.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    nps.stacks.lldap.bootstrap.groups = lib.mkIf cfg.oidc.enable {
      ${cfg.oidc.userGroup} = {};
    };

    nps.stacks.authelia = lib.mkIf cfg.oidc.enable {
      oidc.clients.${name} = {
        client_name = displayName;
        client_secret = cfg.oidc.clientSecretHash;
        public = false;
        authorization_policy = name;
        require_pkce = false;
        pkce_challenge_method = "";
        pre_configured_consent_duration = config.nps.stacks.authelia.oidc.defaultConsentDuration;
        redirect_uris = [
          "${cfg.containers.${name}.traefik.serviceUrl}/api/v1/auth/callback/oidc"
        ];
        token_endpoint_auth_method = "client_secret_basic";
      };

      settings.identity_providers.oidc.authorization_policies.${name} = {
        default_policy = "deny";
        rules = [
          {
            policy = config.nps.stacks.authelia.defaultAllowPolicy;
            subject = "group:${cfg.oidc.userGroup}";
          }
        ];
      };
    };

    services.podman.containers = {
      # Frontend: serves the SPA and proxies /api/ to the backend. The only container routed by Traefik.
      ${name} = {
        image = "docker.io/letehaha/budget-tracker-fe:v0.35.7";
        extraEnv = {
          IS_SELF_HOST = true;
          SKIP_LANDING = true;
          LISTEN_PORT = frontendPort;
          BACKEND_URL = backendUrl;
        };
        wantsContainer = ["${name}-api"];
        stack = name;
        port = frontendPort;
        traefik.name = name;
        dashboard = {
          inherit category description;
          name = displayName;
          icon = "di:moneymatter";
        };
      };

      # Backend API. Internal only: reached through the frontend's /api/ proxy.
      "${name}-api" = {
        image = "docker.io/letehaha/budget-tracker-be:v0.35.7";
        volumeMap.attachments = "${storage}/attachments:/app/packages/backend/data/attachments";
        extraEnv =
          {
            NODE_ENV = "production";
            IS_SELF_HOST = true;
            SYSTEM_DEMO_DISABLED = true;
            BETTER_AUTH_URL = cfg.containers.${name}.traefik.serviceUrl;
            AUTH_ORIGIN = cfg.containers.${name}.traefik.serviceUrl;
            APPLICATION_HOST = "0.0.0.0";
            APPLICATION_PORT = backendPort;
            APPLICATION_DB_HOST = "${name}-db";
            APPLICATION_DB_PORT = 5432;
            APPLICATION_DB_USERNAME = name;
            APPLICATION_DB_DATABASE = name;
            APPLICATION_DB_DIALECT = "postgres";
            APPLICATION_DB_PASSWORD.fromFile = cfg.db.passwordFile;
            APPLICATION_REDIS_HOST = "${name}-redis";
            APPLICATION_JWT_SECRET.fromFile = cfg.jwtSecretFile;
            APP_SESSION_ID_SECRET.fromFile = cfg.sessionIdSecretFile;
            BETTER_AUTH_SECRET.fromFile = cfg.betterAuthSecretFile;
          }
          // lib.optionalAttrs (cfg.adminUsers != []) {
            ADMIN_USERS = lib.concatStringsSep "," cfg.adminUsers;
          }
          // lib.optionalAttrs cfg.oidc.enable {
            OIDC_ISSUER = config.nps.containers.authelia.traefik.serviceUrl;
            OIDC_CLIENT_ID = name;
            OIDC_CLIENT_SECRET.fromFile = cfg.oidc.clientSecretFile;
            OIDC_PROVIDER_NAME = "Authelia";
            OIDC_TRUST_EMAIL = cfg.oidc.trustEmail;
          };
        wantsContainer =
          ["${name}-db" "${name}-redis" "currency-rates-api"]
          ++ lib.optional cfg.oidc.enable "authelia";
        stack = name;
      };

      "${name}-db" = {
        image = "docker.io/postgres:16";
        volumeMap.data = "${storage}/db:/var/lib/postgresql/data";
        extraEnv = {
          POSTGRES_USER = name;
          POSTGRES_DB = name;
          POSTGRES_PASSWORD.fromFile = cfg.db.passwordFile;
        };
        stack = name;
      };

      "${name}-redis" = {
        image = "docker.io/redis:7";
        volumeMap.data = "${storage}/redis:/data";
        stack = name;
      };

      # Currency exchange rates. Internal only.
      "currency-rates-api" = {
        image = "docker.io/letehaha/currency-rates-api:v0.2.2";
        user = "${toString config.nps.defaultUid}:${toString config.nps.defaultGid}";
        volumeMap.data = "${storage}/currency-rates:/app/data";
        extraEnv = {
          DATABASE_URL = "sqlite:/app/data/currency_rates.db?mode=rwc";
          HOST = "0.0.0.0";
          PORT = 8080;
          DEFAULT_API_BASE = "USD";
          SEED_ON_STARTUP = true;
          SYNC_ON_STARTUP = true;
          SYNC_CRON = "0 0 8,12,16,20 * * *";
          RUST_LOG = "currency_rates=info,tower_http=info";
        };
        stack = name;
      };
    };
  };
}
