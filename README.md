# sTATUS v1.0

## 1. Supabase (base de dados)
1. supabase.com → New project (região na Europa). Espera que fique pronto.
2. Menu **SQL Editor** → cola todo o `supabase.sql`.
3. Na linha `pw text := 'ESCREVE_AQUI'` (perto do fim) escreve a password do admin (mínimo 8). Só no Supabase, nunca no GitHub.
4. **Run**. Deve dizer *Success*.
5. Botão **Connect** (ou Settings → API Keys): copia o **Project URL** e a **Publishable key** (`sb_publishable_…`).

## 2. GitHub
1. New repository → nome `status`.
2. **Add file → Upload files** → arrasta os ficheiros que estão DENTRO do zip (não o zip) → Commit.
3. Abre `config.js` → lápis → cola o Project URL e a Publishable key → Commit.

## 3. Netlify
1. Add new project → Import an existing project → GitHub → escolhe `status`.
2. Build command vazio, Publish directory `.` → Deploy.

Não é preciso copiar nada do Netlify para o Supabase.

## 4. Primeiro uso
1. Abre o endereço do Netlify → utilizador `admin` + a tua password.
2. Configuração → cria o diretor do SEM e o comandante dos bombeiros (password modelo).
3. Eles entram, mudam a password em Configuração e criam as contas dos efetivos.

## Atualizações
Nova versão = substituir `index.html` no GitHub. O Netlify publica sozinho. Não apagues o teu `config.js`.
Se uma versão trouxer um `supabase.sql` novo, será indicado.
