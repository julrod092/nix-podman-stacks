Personal finance and budgeting app (self-hostable, AGPL-3.0)

- [Github](https://github.com/letehaha/moneymatter)
- [Website](https://github.com/letehaha/moneymatter/tree/main/self-hosting)

## Example

```nix
{config, ...}: {
  nps.stacks.moneymatter = {
    enable = true;
    jwtSecretFile = config.sops.secrets."moneymatter/jwt".path;
    sessionIdSecretFile = config.sops.secrets."moneymatter/session".path;
    betterAuthSecretFile = config.sops.secrets."moneymatter/auth".path;
    db.passwordFile = config.sops.secrets."moneymatter/db_password".path;
    oidc = {
      enable = true;
      clientSecretHash = "$pbkdf2-sha512$...";
      clientSecretFile = config.sops.secrets."moneymatter/authelia/client_secret".path;
    };
  };
}
```

## Notes

- Containers: frontend (Traefik-routed), backend, Postgres, Redis and a currency-rates service. Only the frontend is exposed. The frontend proxies `/api/` to the backend.
- Generate the three secrets with `openssl rand -base64 32`.
- OIDC: members of the `moneymatter_user` LLDAP group can log in. Account linking by email is off by default; set `oidc.trustEmail = true` only when the identity provider verifies emails (Authelia does).
- Signups are not capped by this module. Set `SYSTEM_MAX_SIGNUPS_ALLOWED` yourself if you want a cap.
