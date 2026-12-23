-- ============================================================================
-- Supabase Schema: highsales_gemini (eL Systems High-Ticket Funnel)
-- Project: nlrgdhpmsittuwiiindq (eL Vision Group)
-- Security: RLS enabled on all tables; zero public SELECT/UPDATE/DELETE.
--           Writes go strictly through Edge Function `highsales_gemini_intake`
--           using service_role + server-side validation.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.highsales_gemini_leads (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  full_name text NOT NULL CHECK (char_length(trim(full_name)) BETWEEN 1 AND 200),
  brand_target text NOT NULL CHECK (char_length(trim(brand_target)) BETWEEN 1 AND 300),
  contact text NOT NULL CHECK (char_length(trim(contact)) BETWEEN 3 AND 200),
  market text NOT NULL CHECK (char_length(trim(market)) BETWEEN 1 AND 100),
  monthly_revenue text NOT NULL,
  monthly_ad_spend text NOT NULL,
  pain_point text,
  qualification_tier text NOT NULL DEFAULT 'QUALIFIED_HIGH_TICKET'
    CHECK (qualification_tier IN ('QUALIFIED_HIGH_TICKET', 'AUDIT_ENTRY')),
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'audit_sent', 'call_booked', 'audit_paid', 'closed_won', 'closed_lost')),
  utm_source text,
  utm_medium text,
  utm_campaign text,
  referrer text,
  page_url text,
  wa_notified boolean NOT NULL DEFAULT false,
  notes text
);

CREATE TABLE IF NOT EXISTS public.highsales_gemini_scans (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT now(),
  brand_target text NOT NULL CHECK (char_length(trim(brand_target)) BETWEEN 1 AND 300),
  page_url text,
  referrer text,
  utm_source text,
  utm_campaign text,
  converted_to_lead_id bigint REFERENCES public.highsales_gemini_leads(id) ON DELETE SET NULL
);

-- Indexes for dashboard filtering, sorting, and FK lookups
CREATE INDEX IF NOT EXISTS idx_highsales_gemini_leads_created_at
  ON public.highsales_gemini_leads (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_highsales_gemini_leads_status_tier
  ON public.highsales_gemini_leads (status, qualification_tier);

CREATE INDEX IF NOT EXISTS idx_highsales_gemini_leads_market
  ON public.highsales_gemini_leads (market);

CREATE INDEX IF NOT EXISTS idx_highsales_gemini_scans_created_at
  ON public.highsales_gemini_scans (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_highsales_gemini_scans_lead_id
  ON public.highsales_gemini_scans (converted_to_lead_id)
  WHERE converted_to_lead_id IS NOT NULL;

-- Automatic updated_at trigger (SECURITY INVOKER, pinned search_path)
CREATE OR REPLACE FUNCTION public.highsales_gemini_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_highsales_gemini_leads_updated_at
  ON public.highsales_gemini_leads;

CREATE TRIGGER trg_highsales_gemini_leads_updated_at
  BEFORE UPDATE ON public.highsales_gemini_leads
  FOR EACH ROW
  EXECUTE FUNCTION public.highsales_gemini_set_updated_at();

-- Strict Row Level Security (RLS)
ALTER TABLE public.highsales_gemini_leads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.highsales_gemini_scans ENABLE ROW LEVEL SECURITY;

-- Lock down direct REST access from public anon/authenticated roles
REVOKE ALL ON TABLE public.highsales_gemini_leads FROM anon, authenticated;
REVOKE ALL ON TABLE public.highsales_gemini_scans FROM anon, authenticated;
GRANT ALL ON TABLE public.highsales_gemini_leads TO service_role;
GRANT ALL ON TABLE public.highsales_gemini_scans TO service_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role;
