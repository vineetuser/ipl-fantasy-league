// Public browser configuration. Publishable keys are designed for client-side use.
// Database access is still protected by the Row Level Security policies in supabase/schema.sql.
(() => {
  const SUPABASE_URL = "https://mjorqmxmdhhjjgqpthiq.supabase.co";
  const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_2pXnm1_O8RFxwiThbKxmtA_X8z_IBIt";

  const statusEl = document.getElementById("backendStatus");
  const authButton = document.getElementById("supabaseAuthBtn");
  const dialog = document.getElementById("supabaseAuthDialog");
  const emailInput = document.getElementById("supabaseAuthEmail");
  const sendButton = document.getElementById("sendSupabaseMagicLink");
  const signOutButton = document.getElementById("supabaseSignOutBtn");
  const messageEl = document.getElementById("supabaseAuthMessage");

  function setMessage(message, isError = false) {
    if (!messageEl) return;
    messageEl.textContent = message;
    messageEl.style.color = isError ? "#ff9a94" : "#c4f36b";
  }

  function setSession(session) {
    const user = session && session.user;
    if (authButton) authButton.textContent = user ? "Account" : "Supabase sign in";
    if (signOutButton) signOutButton.hidden = !user;
    if (emailInput) {
      emailInput.value = user?.email || emailInput.value || "";
      emailInput.disabled = Boolean(user);
    }
    if (user) {
      setMessage("Signed in as " + (user.email || "your account") + ". Tournament data is still local until the next sync step.");
    } else {
      setMessage("Sign in with an email link. Add this site to Supabase Auth redirect URLs first.");
    }
  }

  function showDialog() {
    if (dialog && typeof dialog.showModal === "function") dialog.showModal();
  }

  function init() {
    if (!window.supabase || typeof window.supabase.createClient !== "function") {
      if (statusEl) statusEl.textContent = "SUPABASE SDK UNAVAILABLE";
      if (authButton) authButton.disabled = true;
      return;
    }

    const client = window.supabase.createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true }
    });
    window.iplSupabase = client;

    if (statusEl) statusEl.textContent = "LOCAL DATA · CLOUD AUTH READY";
    if (authButton) authButton.addEventListener("click", showDialog);

    if (sendButton) {
      sendButton.addEventListener("click", async () => {
        const email = (emailInput?.value || "").trim();
        if (!email) {
          setMessage("Enter your email address first.", true);
          emailInput?.focus();
          return;
        }
        sendButton.disabled = true;
        sendButton.textContent = "Sending link…";
        const redirectTo = window.location.origin + window.location.pathname;
        const { error } = await client.auth.signInWithOtp({
          email,
          options: { emailRedirectTo: redirectTo }
        });
        sendButton.disabled = false;
        sendButton.textContent = "Send sign-in link";
        if (error) {
          setMessage(error.message, true);
        } else {
          setMessage("Sign-in link sent to " + email + ". Open it on this device to finish signing in.");
        }
      });
    }

    if (signOutButton) {
      signOutButton.addEventListener("click", async () => {
        const { error } = await client.auth.signOut();
        if (error) setMessage(error.message, true);
        else setMessage("Signed out.");
      });
    }

    client.auth.getSession().then(({ data, error }) => {
      if (error) setMessage(error.message, true);
      else setSession(data.session);
    });

    client.auth.onAuthStateChange((_event, session) => setSession(session));
    setMessage("Supabase client loaded. Sign in to test email authentication.");
  }

  init();
})();
