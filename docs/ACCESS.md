# Access register

Which systems this project uses, who owns them, and how people sign in.

**No secrets here, ever.** This file records *how* access works, never the credentials themselves.
No passwords, API keys, tokens, recovery codes, connection strings or secret URLs.
Secrets belong in a password manager or the platform's secret store (for example, Vercel or
GitHub Actions environment variables), and locally only in git-ignored `.env.local` files.

| System | Owner | Login method | MFA on? | Source of truth for |
|---|---|---|---|---|
|  |  |  |  |  |

**How to fill it in**
- **System:** the service, e.g. GitHub, Supabase, Vercel.
- **Owner:** the role responsible for the account, e.g. "Project owner". Avoid personal emails.
- **Login method:** e.g. "GitHub SSO", "Email + password (in password manager)".
- **MFA on?:** Yes / No. Any "No" is a to-do.
- **Source of truth for:** what lives there, e.g. "Source code", "Database and auth users", "Deployments".
