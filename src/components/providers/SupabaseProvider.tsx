"use client";

import { createContext, useContext, useEffect, useState } from "react";
import type { SupabaseClient, Session } from "@supabase/supabase-js";
import { createClient } from "@/src/utils/supabase/client";

type SupabaseContextType = {
  supabase: SupabaseClient | null;
  session: Session | null;
  isLoaded: boolean;
};

const SupabaseContext = createContext<SupabaseContextType>({
  supabase: null,
  session: null,
  isLoaded: false,
});

export default function SupabaseProvider({ children }: { children: React.ReactNode }) {
  const [supabase, setSupabase] = useState<SupabaseClient | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [isLoaded, setIsLoaded] = useState(false);

  // Initialize client on mount (client-side only)
  useEffect(() => {
    if (typeof window === 'undefined') {
      setIsLoaded(true);
      return;
    }

    const client = createClient();
    console.log('Supabase client created:', !!client);
    
    if (!client) {
      console.error('Failed to create Supabase client - check environment variables');
      setIsLoaded(true);
      return;
    }

    setSupabase(client);

    // Only swap the session object when the signed-in user actually changes
    // (see the onAuthStateChange comment below).
    const keepIfSameUser = (next: Session | null) =>
      setSession((prev) => (prev?.user?.id === next?.user?.id ? prev : next));

    client.auth.getSession().then(({ data }: { data: { session: Session | null } }) => {
      keepIfSameUser(data.session);
      setIsLoaded(true);
    });

    // Supabase fires auth events on token refresh (hourly), on INITIAL_SESSION,
    // and on SIGNED_IN whenever the tab regains focus. Each event carries a new
    // session object. Replacing it in context re-ran every effect that depends
    // on `session` (feed reload, notification polling reset, ...), which drove
    // egress up. Keep the same object while the signed-in user is unchanged.
    // The Supabase client manages fresh tokens internally, and nothing here
    // reads session.access_token.
    const { data: listener } = client.auth.onAuthStateChange((_event: any, next: Session | null) => {
      keepIfSameUser(next);
    });

    return () => {
      listener.subscription.unsubscribe();
    };
  }, []);

  return (
    <SupabaseContext.Provider value={{ supabase, session, isLoaded }}>
      {children}
    </SupabaseContext.Provider>
  );
}

export const useSupabase = () => {
  const context = useContext(SupabaseContext);
  if (context === undefined) {
    throw new Error("useSupabase must be used inside SupabaseProvider");
  }
  return context;
};