--
-- PostgreSQL database dump
--

\restrict CCFSIsSWwRdFiLzaZBNb0qVicMEDUUP30av0LYcV7IDJdjhHDo2g34a6anzeeXT

-- Dumped from database version 16.11 (Debian 16.11-1.pgdg13+1)
-- Dumped by pg_dump version 16.11 (Debian 16.11-1.pgdg13+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: audit; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA audit;


--
-- Name: SCHEMA audit; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA audit IS 'get audit structure';


--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

-- *not* creating schema, since initdb creates it


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS '';


--
-- Name: recyclebin; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA recyclebin;


--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: tablefunc; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS tablefunc WITH SCHEMA public;


--
-- Name: EXTENSION tablefunc; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION tablefunc IS 'functions that manipulate whole tables, including crosstab';


--
-- Name: prevent_double_booking(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_double_booking() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Check if this technician already has an active booking for the same slot
    IF EXISTS (
        SELECT 1
        FROM public.order_technicians ot
        WHERE ot.technician_id = NEW.technician_id
          AND ot.slot_id = NEW.slot_id
          AND ot.assignment_status = 'ASSIGNED'
          AND ot.is_active = true
          AND ot.order_technician_id <> NEW.order_technician_id
    ) THEN
        RAISE EXCEPTION 'Technician % is already assigned to slot %', NEW.technician_id, NEW.slot_id;
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: prevent_overlapping_bookings(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_overlapping_bookings() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    new_start TIMESTAMP;
    new_end   TIMESTAMP;
BEGIN
    -- Construct start & end time for the new booking
    SELECT (NEW_SLOT.slot_date + NEW_SLOT.start_time),
           (NEW_SLOT.slot_date + NEW_SLOT.end_time)
    INTO new_start, new_end
    FROM public.service_slots NEW_SLOT
    WHERE NEW_SLOT.slot_id = NEW.slot_id;

    -- Check for conflicts
    IF EXISTS (
        SELECT 1
        FROM public.order_technicians ot
        JOIN public.service_slots ss ON ot.slot_id = ss.slot_id
        WHERE ot.technician_id = NEW.technician_id
          AND ot.assignment_status = 'ASSIGNED'
          AND ot.is_active = true
          AND ot.order_technician_id <> COALESCE(NEW.order_technician_id, '00000000-0000-0000-0000-000000000000')
          AND (
                -- Overlapping condition
                (ss.slot_date + ss.start_time, ss.slot_date + ss.end_time) OVERLAPS (new_start, new_end)
                OR
                -- Enforce 1-hour gap before or after
                (new_start BETWEEN (ss.slot_date + ss.start_time - INTERVAL '1 hour') AND (ss.slot_date + ss.end_time + INTERVAL '1 hour'))
                OR
                (new_end BETWEEN (ss.slot_date + ss.start_time - INTERVAL '1 hour') AND (ss.slot_date + ss.end_time + INTERVAL '1 hour'))
              )
    ) THEN
        RAISE EXCEPTION 'Technician % already has a job overlapping or within 1 hour gap of slot %',
            NEW.technician_id, NEW.slot_id;
    END IF;

    RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id uuid NOT NULL,
    name character varying(191) NOT NULL,
    last_name character varying(191),
    username character varying(191),
    photo character varying(191),
    role_id uuid,
    is_customer boolean DEFAULT false NOT NULL,
    mobile_verified_at timestamp without time zone,
    email character varying(191),
    is_verified boolean DEFAULT false NOT NULL,
    verify_code character varying(191),
    email_verified_at timestamp without time zone,
    password character varying(191) NOT NULL,
    notification_preference character varying(191) DEFAULT 'mail'::character varying NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    avatar character varying(191),
    image character varying(255),
    slug character varying(191),
    phone character varying(191),
    date_of_birth date,
    description text,
    secret_login boolean DEFAULT false NOT NULL,
    lang_code character varying(191) DEFAULT 'en'::character varying NOT NULL,
    currency_id uuid,
    currency_code character varying(191) DEFAULT 'INR'::character varying NOT NULL,
    commision_type_id integer,
    commision_rate real,
    remember_token character varying(100),
    created_at timestamp without time zone,
    updated_at timestamp without time zone,
    updated_by uuid,
    created_by uuid,
    two_factor_enabled boolean,
    lockout_end timestamp with time zone,
    lockout_enabled boolean DEFAULT true NOT NULL,
    access_failed_count integer DEFAULT 0 NOT NULL,
    security_stamp text DEFAULT (gen_random_uuid())::text NOT NULL
);


--
-- Name: sp_get_usersearch(character varying, character varying, character varying); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sp_get_usersearch(p_search_username character varying DEFAULT NULL::character varying, p_search_email character varying DEFAULT NULL::character varying, p_search_phone character varying DEFAULT NULL::character varying) RETURNS SETOF public.users
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT u.*
    FROM public.users u
    WHERE
        (p_search_username IS NULL OR u.username = p_search_username)
    AND (p_search_email IS NULL OR u.email = p_search_email)
    AND (p_search_phone IS NULL OR u.phone = p_search_phone);
END;
$$;


--
-- Name: user_search(character varying, character varying, character varying); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.user_search(p_search_username character varying DEFAULT NULL::character varying, p_search_email character varying DEFAULT NULL::character varying, p_search_phone character varying DEFAULT NULL::character varying) RETURNS TABLE(id uuid, name character varying, last_name character varying, username character varying, email character varying, phone character varying, is_active boolean, is_verified boolean, created_at timestamp without time zone)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        u.id,
        u.name,
        u.last_name,
        u.username,
        u.email,
        u.phone,
        u.is_active,
        u.is_verified,
        u.created_at
    FROM public.users u
    WHERE
        (
            p_search_username IS NOT NULL
            AND u.username = p_search_username
        )
        OR
        (
            p_search_email IS NOT NULL
            AND u.email = p_search_email
        )
        OR
        (
            p_search_phone IS NOT NULL
            AND u.phone = p_search_phone
        );
END;
$$;


--
-- Name: user_search(character varying, character varying, character varying, refcursor); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.user_search(IN p_search_username character varying DEFAULT NULL::character varying, IN p_search_email character varying DEFAULT NULL::character varying, IN p_search_phone character varying DEFAULT NULL::character varying, INOUT p_result refcursor DEFAULT 'user_cursor'::refcursor)
    LANGUAGE plpgsql
    AS $$
BEGIN
    OPEN p_result FOR
    SELECT
        u.id,
        u.name,
        u.last_name,
        u.username,
        u.email,
        u.phone,
        u.is_active,
        u.is_verified,
        u.created_at
    FROM public.users u
    WHERE
        (
            p_search_username IS NOT NULL
            AND u.username = p_search_username
        )
        OR
        (
            p_search_email IS NOT NULL
            AND u.email = p_search_email
        )
        OR
        (
            p_search_phone IS NOT NULL
            AND u.phone = p_search_phone
        );
END;
$$;


--
-- Name: restore_user_from_recyclebin(uuid); Type: PROCEDURE; Schema: recyclebin; Owner: -
--

CREATE PROCEDURE recyclebin.restore_user_from_recyclebin(IN _id uuid)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_user RECORD;
    v_new_id UUID;
    v_conflict_note TEXT := '';
BEGIN
    -- Ensure user exists in recyclebin
    SELECT * INTO v_user
    FROM recyclebin.users_deleted
    WHERE id = _id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No deleted user found with id %', _id;
    END IF;

    -- Default new id = original id
    v_new_id := v_user.id;

    -- Check for conflict on ID
    IF EXISTS (SELECT 1 FROM public.users WHERE id = v_user.id) THEN
        v_new_id := gen_random_uuid();
        v_conflict_note := v_conflict_note || 'ID conflict resolved; ';
    END IF;

    -- Check for conflict on email
    IF EXISTS (SELECT 1 FROM public.users WHERE email = v_user.email) THEN
        v_conflict_note := v_conflict_note || 'Email conflict resolved; ';
        v_user.email := v_user.email || '_restored';
    END IF;

    -- Check for conflict on username if it exists
    IF EXISTS (SELECT 1 FROM information_schema.columns 
               WHERE table_name='users' AND column_name='username') THEN
        IF v_user.username IS NOT NULL 
           AND EXISTS (SELECT 1 FROM public.users WHERE username = v_user.username) THEN
            v_conflict_note := v_conflict_note || 'Username conflict resolved; ';
            v_user.username := v_user.username || '_restored';
        END IF;
    END IF;

    -- Insert back into main table
    EXECUTE format(
        'INSERT INTO public.users (%s) VALUES (%s)',
        string_agg(quote_ident(column_name), ', '),
        string_agg(format('%%L', (v_user).*)::text, ', ')
    )
    FROM information_schema.columns
    WHERE table_name='users'
      AND table_schema='public';

    -- Log restore into audit table
    INSERT INTO audit.restore_audit
    (old_id, new_id, old_email, new_email, old_username, new_username, conflict_note)
    VALUES
    (v_user.id, v_new_id, v_user.email, v_user.email, v_user.username, v_user.username, v_conflict_note);

    -- Remove from recyclebin
    DELETE FROM recyclebin.users_deleted WHERE id = _id;
END;
$$;


--
-- Name: restore_users(uuid, text, timestamp with time zone, timestamp with time zone); Type: PROCEDURE; Schema: recyclebin; Owner: -
--

CREATE PROCEDURE recyclebin.restore_users(IN _id uuid DEFAULT NULL::uuid, IN _email text DEFAULT NULL::text, IN _from timestamp with time zone DEFAULT NULL::timestamp with time zone, IN _to timestamp with time zone DEFAULT NULL::timestamp with time zone)
    LANGUAGE plpgsql
    AS $$
DECLARE
    rec RECORD;
BEGIN
    -- Case 1: Restore by ID
    IF _id IS NOT NULL THEN
        CALL restore_user_from_recyclebin(_id);
        RETURN;
    END IF;

    -- Case 2: Restore by Email
    IF _email IS NOT NULL THEN
        FOR rec IN
            SELECT id FROM recyclebin.users_deleted WHERE email = _email
        LOOP
            CALL restore_user_from_recyclebin(rec.id);
        END LOOP;
        RETURN;
    END IF;

    -- Case 3: Restore by Date Range
    IF _from IS NOT NULL AND _to IS NOT NULL THEN
        FOR rec IN
            SELECT id FROM recyclebin.users_deleted
            WHERE deleted_at BETWEEN _from AND _to
        LOOP
            CALL restore_user_from_recyclebin(rec.id);
        END LOOP;
        RETURN;
    END IF;

    -- Case 4: Restore All (if nothing passed)
    IF _id IS NULL AND _email IS NULL AND _from IS NULL AND _to IS NULL THEN
        FOR rec IN SELECT id FROM recyclebin.users_deleted LOOP
            CALL restore_user_from_recyclebin(rec.id);
        END LOOP;
        RETURN;
    END IF;
END;
$$;


--
-- Name: permissions; Type: TABLE; Schema: audit; Owner: -
--

CREATE TABLE audit.permissions (
    permission_id uuid DEFAULT gen_random_uuid() NOT NULL,
    permission_name character varying(150) NOT NULL,
    description text,
    is_active boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    created_by_user_id uuid,
    updated_by_user_id uuid
);


--
-- Name: restore_audit; Type: TABLE; Schema: audit; Owner: -
--

CREATE TABLE audit.restore_audit (
    audit_id bigint NOT NULL,
    old_id uuid NOT NULL,
    new_id uuid NOT NULL,
    old_email text,
    new_email text,
    old_username text,
    new_username text,
    restored_at timestamp with time zone DEFAULT now(),
    restored_by text DEFAULT CURRENT_USER,
    conflict_note text,
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: restore_audit_audit_id_seq; Type: SEQUENCE; Schema: audit; Owner: -
--

CREATE SEQUENCE audit.restore_audit_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: restore_audit_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: audit; Owner: -
--

ALTER SEQUENCE audit.restore_audit_audit_id_seq OWNED BY audit.restore_audit.audit_id;


--
-- Name: role_has_permissions; Type: TABLE; Schema: audit; Owner: -
--

CREATE TABLE audit.role_has_permissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    permission_id uuid NOT NULL,
    is_active boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: roles; Type: TABLE; Schema: audit; Owner: -
--

CREATE TABLE audit.roles (
    role_id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_name character varying(100) NOT NULL,
    description text,
    is_active boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: user_roles; Type: TABLE; Schema: audit; Owner: -
--

CREATE TABLE audit.user_roles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    role_id uuid NOT NULL,
    is_active boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: appliance_categories; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.appliance_categories (
    category_id uuid DEFAULT gen_random_uuid() NOT NULL,
    category_name character varying(100) NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    is_active boolean DEFAULT false
);


--
-- Name: appliances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.appliances (
    appliance_id uuid DEFAULT gen_random_uuid() NOT NULL,
    category_id uuid NOT NULL,
    appliance_name character varying(100) NOT NULL,
    description text,
    icon_url text,
    icon_width integer DEFAULT 48,
    icon_height integer DEFAULT 48,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: brand_appliances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.brand_appliances (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    brand_id uuid NOT NULL,
    appliance_id uuid NOT NULL,
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: brands; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.brands (
    brand_id uuid DEFAULT gen_random_uuid() NOT NULL,
    brand_name character varying(150) NOT NULL,
    description text,
    website_url text,
    logo_url text,
    is_active boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: cancellation_policies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cancellation_policies (
    policy_id uuid DEFAULT gen_random_uuid() NOT NULL,
    policy_name character varying(100) NOT NULL,
    description text,
    free_cancellation_before_hours integer,
    cancellation_fee numeric(10,2) DEFAULT 0,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: cashback_rewards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cashback_rewards (
    cashback_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    order_id uuid NOT NULL,
    amount numeric(10,2) NOT NULL,
    credited boolean DEFAULT false,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: coupon_allowed_users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupon_allowed_users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    coupon_id uuid NOT NULL,
    user_id uuid,
    allowed_email character varying(150),
    allowed_phone character varying(20),
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: coupons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupons (
    coupon_id uuid DEFAULT gen_random_uuid() NOT NULL,
    code character varying(50) NOT NULL,
    description text,
    discount_type character varying(20) NOT NULL,
    discount_value numeric(10,2) NOT NULL,
    min_order_value numeric(10,2) DEFAULT 0,
    usage_limit integer,
    per_user_limit integer,
    valid_from timestamp with time zone NOT NULL,
    valid_to timestamp with time zone NOT NULL,
    coupon_type character varying(20) DEFAULT 'NORMAL'::character varying NOT NULL,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: invoice_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invoice_items (
    invoice_item_id uuid DEFAULT gen_random_uuid() NOT NULL,
    invoice_id uuid NOT NULL,
    service_id uuid NOT NULL,
    description text,
    quantity integer DEFAULT 1,
    unit_price numeric(10,2) NOT NULL,
    line_total numeric(10,2) NOT NULL,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: invoices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invoices (
    invoice_id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    invoice_number character varying(50) NOT NULL,
    issue_date timestamp with time zone DEFAULT now(),
    due_date timestamp with time zone,
    subtotal numeric(10,2) NOT NULL,
    taxes numeric(10,2) DEFAULT 0,
    fees numeric(10,2) DEFAULT 0,
    discount numeric(10,2) DEFAULT 0,
    tip numeric(10,2) DEFAULT 0,
    total_amount numeric(10,2) NOT NULL,
    status character varying(20) DEFAULT 'UNPAID'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: orders; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.orders (
    order_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    status character varying(50) DEFAULT 'PENDING'::character varying,
    contact_phone character varying(20),
    contact_name character varying(100),
    subtotal numeric(10,2) NOT NULL,
    taxes numeric(10,2) DEFAULT 0,
    fees numeric(10,2) DEFAULT 0,
    discount numeric(10,2) DEFAULT 0,
    total_amount numeric(10,2) NOT NULL,
    applied_coupon_id uuid,
    cancellation_policy_id uuid,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.payments (
    payment_id uuid DEFAULT gen_random_uuid() NOT NULL,
    invoice_id uuid NOT NULL,
    payment_method character varying(50) NOT NULL,
    transaction_id character varying(100),
    amount numeric(10,2) NOT NULL,
    payment_date timestamp with time zone DEFAULT now(),
    status character varying(20) DEFAULT 'SUCCESS'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.services (
    service_id uuid DEFAULT gen_random_uuid() NOT NULL,
    appliance_id uuid NOT NULL,
    service_name character varying(150) NOT NULL,
    description text,
    price numeric(10,2) NOT NULL,
    duration_minutes integer NOT NULL,
    warranty_days integer DEFAULT 60,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: customer_invoice_view; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.customer_invoice_view AS
 SELECT u.id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    o.order_id,
    o.status AS order_status,
    o.contact_name,
    o.contact_phone,
    i.invoice_id,
    i.invoice_number,
    i.issue_date,
    i.due_date,
    i.subtotal,
    i.taxes,
    i.fees,
    i.discount,
    i.tip,
    i.total_amount AS invoice_total,
    i.status AS invoice_status,
    it.invoice_item_id,
    s.service_name,
    it.description AS item_description,
    it.quantity,
    it.unit_price,
    it.line_total,
    p.payment_id,
    p.payment_method,
    p.transaction_id,
    p.amount AS payment_amount,
    p.payment_date,
    p.status AS payment_status
   FROM (((((public.invoices i
     JOIN public.orders o ON ((i.order_id = o.order_id)))
     JOIN public.users u ON ((o.user_id = u.id)))
     JOIN public.invoice_items it ON ((i.invoice_id = it.invoice_id)))
     JOIN public.services s ON ((it.service_id = s.service_id)))
     LEFT JOIN public.payments p ON ((i.invoice_id = p.invoice_id)));


--
-- Name: dead_letter_sms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.dead_letter_sms (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    message_id character varying(100) NOT NULL,
    mobile_number character varying(20) NOT NULL,
    message text NOT NULL,
    failure_reason text NOT NULL,
    device_id character varying(100) NOT NULL,
    sim_slot integer DEFAULT 1 NOT NULL,
    retry_count integer DEFAULT 0 NOT NULL,
    error_details text,
    created_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: order_technicians; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.order_technicians (
    order_technician_id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    technician_id uuid NOT NULL,
    slot_id uuid NOT NULL,
    assignment_status character varying(50) DEFAULT 'ASSIGNED'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: service_slots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.service_slots (
    slot_id uuid DEFAULT gen_random_uuid() NOT NULL,
    slot_date date NOT NULL,
    start_time time without time zone NOT NULL,
    end_time time without time zone NOT NULL,
    duration_minutes integer NOT NULL,
    max_bookings integer DEFAULT 1,
    is_online_payment_only boolean DEFAULT false,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: technician_slots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.technician_slots (
    technician_slot_id uuid DEFAULT gen_random_uuid() NOT NULL,
    technician_id uuid NOT NULL,
    slot_id uuid NOT NULL,
    is_available boolean DEFAULT true,
    is_assigned boolean DEFAULT false,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: technicians; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.technicians (
    technician_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    biodata text,
    rating numeric(3,2),
    jobs_completed integer DEFAULT 0,
    verified boolean DEFAULT true,
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: dispatch_board_daily; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.dispatch_board_daily AS
 SELECT ss.slot_date,
    ss.start_time,
    ss.end_time,
    ss.duration_minutes,
    t.technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    t.rating,
    t.jobs_completed,
    t.verified,
        CASE
            WHEN ((ot.order_id IS NOT NULL) AND ((ot.assignment_status)::text = 'ASSIGNED'::text)) THEN 'BOOKED'::text
            WHEN (ts.is_available = true) THEN 'AVAILABLE'::text
            ELSE 'UNAVAILABLE'::text
        END AS slot_status,
    ot.order_id,
    o.status AS order_status,
    o.contact_name,
    o.contact_phone,
    i.invoice_number,
    i.status AS invoice_status
   FROM ((((((public.service_slots ss
     JOIN public.technician_slots ts ON ((ss.slot_id = ts.slot_id)))
     JOIN public.technicians t ON ((ts.technician_id = t.technician_id)))
     JOIN public.users u ON ((t.user_id = u.id)))
     LEFT JOIN public.order_technicians ot ON (((ts.technician_id = ot.technician_id) AND (ss.slot_id = ot.slot_id))))
     LEFT JOIN public.orders o ON ((ot.order_id = o.order_id)))
     LEFT JOIN public.invoices i ON ((o.order_id = i.order_id)))
  ORDER BY ss.slot_date, ss.start_time, (concat_ws(' '::text, u.name, u.last_name));


--
-- Name: gateway_device_status; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gateway_device_status (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    device_id character varying(100) NOT NULL,
    last_heartbeat timestamp without time zone DEFAULT now() NOT NULL,
    battery_percentage integer DEFAULT 0 NOT NULL,
    signal_strength integer DEFAULT 0 NOT NULL,
    network_type character varying(20) DEFAULT ''::character varying NOT NULL,
    is_charging boolean DEFAULT false NOT NULL,
    sim1_active boolean DEFAULT true NOT NULL,
    sim2_active boolean DEFAULT true NOT NULL,
    pending_sms_count integer DEFAULT 0 NOT NULL,
    available_storage_mb integer DEFAULT 0 NOT NULL,
    health_score integer DEFAULT 100 NOT NULL,
    is_online boolean DEFAULT false NOT NULL
);


--
-- Name: order_slots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.order_slots (
    order_slot_id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    slot_id uuid NOT NULL,
    booking_status character varying(50) DEFAULT 'BOOKED'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: order_tips; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.order_tips (
    tip_id uuid DEFAULT gen_random_uuid() NOT NULL,
    order_id uuid NOT NULL,
    amount numeric(10,2) NOT NULL,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: referral_coupons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.referral_coupons (
    referral_id uuid DEFAULT gen_random_uuid() NOT NULL,
    coupon_id uuid NOT NULL,
    referrer_user_id uuid NOT NULL,
    referred_user_id uuid,
    commission_amount numeric(10,2) DEFAULT 0,
    discount_amount numeric(10,2) DEFAULT 0,
    order_id uuid,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: referral_earnings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.referral_earnings (
    earning_id uuid DEFAULT gen_random_uuid() NOT NULL,
    referral_id uuid NOT NULL,
    referrer_user_id uuid NOT NULL,
    order_id uuid NOT NULL,
    commission_amount numeric(10,2) NOT NULL,
    credited boolean DEFAULT false,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: service_process_steps; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.service_process_steps (
    step_id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    step_order integer NOT NULL,
    step_title character varying(150) NOT NULL,
    step_description text,
    created_at timestamp with time zone DEFAULT now(),
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: service_rate_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.service_rate_cards (
    rate_card_id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    appliance_id uuid NOT NULL,
    spare_part_description text NOT NULL,
    base_price numeric(10,2) NOT NULL,
    duration_minutes integer NOT NULL,
    discount_percent numeric(5,2),
    final_price numeric(10,2) GENERATED ALWAYS AS ((base_price - ((base_price * COALESCE(discount_percent, (0)::numeric)) / (100)::numeric))) STORED,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: service_reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.service_reviews (
    review_id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    user_id uuid NOT NULL,
    rating integer,
    review_text text,
    created_at timestamp with time zone DEFAULT now(),
    update_at timestamp with time zone DEFAULT now(),
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now(),
    CONSTRAINT service_reviews_rating_check CHECK (((rating >= 1) AND (rating <= 5)))
);


--
-- Name: service_warranty; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.service_warranty (
    warranty_id uuid DEFAULT gen_random_uuid() NOT NULL,
    service_id uuid NOT NULL,
    warranty_days integer NOT NULL,
    damage_cover_amount numeric(12,2),
    small_repair_warranty_days integer,
    created_at timestamp with time zone DEFAULT now(),
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: slot_management_view; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.slot_management_view AS
SELECT
    NULL::uuid AS slot_id,
    NULL::date AS slot_date,
    NULL::time without time zone AS start_time,
    NULL::time without time zone AS end_time,
    NULL::integer AS duration_minutes,
    NULL::integer AS max_bookings,
    NULL::boolean AS is_online_payment_only,
    NULL::boolean AS is_active,
    NULL::bigint AS booked_count,
    NULL::bigint AS available_spots;


--
-- Name: sms_delivery_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sms_delivery_log (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    message_id character varying(100) NOT NULL,
    mobile_number character varying(20) NOT NULL,
    device_id character varying(100) NOT NULL,
    sim_slot integer DEFAULT 1 NOT NULL,
    status character varying(20) NOT NULL,
    error_message text,
    attempt_number integer DEFAULT 1 NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: technician_daily_schedule; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_daily_schedule AS
 SELECT t.technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    ss.slot_date,
    ss.start_time,
    ss.end_time,
    ss.duration_minutes,
        CASE
            WHEN ((ot.order_id IS NOT NULL) AND ((ot.assignment_status)::text = 'ASSIGNED'::text)) THEN 'BOOKED'::text
            WHEN (ts.is_available = true) THEN 'AVAILABLE'::text
            ELSE 'UNAVAILABLE'::text
        END AS slot_status,
    ot.order_id,
    o.status AS order_status,
    o.contact_name,
    o.contact_phone,
    i.invoice_number,
    i.status AS invoice_status
   FROM ((((((public.service_slots ss
     JOIN public.technician_slots ts ON ((ss.slot_id = ts.slot_id)))
     JOIN public.technicians t ON ((ts.technician_id = t.technician_id)))
     JOIN public.users u ON ((t.user_id = u.id)))
     LEFT JOIN public.order_technicians ot ON (((ts.technician_id = ot.technician_id) AND (ss.slot_id = ot.slot_id))))
     LEFT JOIN public.orders o ON ((ot.order_id = o.order_id)))
     LEFT JOIN public.invoices i ON ((o.order_id = i.order_id)));


--
-- Name: technician_slot_management_view; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_slot_management_view AS
 SELECT ss.slot_id,
    ss.slot_date,
    ss.start_time,
    ss.end_time,
    t.technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    t.biodata,
    t.rating,
    t.jobs_completed,
    t.verified,
    ts.is_available,
    ts.is_assigned,
    count(ot.order_id) FILTER (WHERE ((ot.assignment_status)::text = 'ASSIGNED'::text)) AS assigned_orders,
        CASE
            WHEN ((ts.is_available = true) AND (ts.is_assigned = false)) THEN 'AVAILABLE'::text
            WHEN (ts.is_assigned = true) THEN 'BOOKED'::text
            ELSE 'UNAVAILABLE'::text
        END AS technician_status
   FROM ((((public.service_slots ss
     JOIN public.technician_slots ts ON ((ss.slot_id = ts.slot_id)))
     JOIN public.technicians t ON ((ts.technician_id = t.technician_id)))
     JOIN public.users u ON ((t.user_id = u.id)))
     LEFT JOIN public.order_technicians ot ON (((ts.technician_id = ot.technician_id) AND (ss.slot_id = ot.slot_id))))
  GROUP BY ss.slot_id, ss.slot_date, ss.start_time, ss.end_time, t.technician_id, u.name, u.last_name, u.email, u.phone, t.biodata, t.rating, t.jobs_completed, t.verified, ts.is_available, ts.is_assigned
  ORDER BY ss.slot_date, ss.start_time, (concat_ws(' '::text, u.name, u.last_name));


--
-- Name: technician_weekly_calendar; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_weekly_calendar AS
 SELECT row_id,
    mon,
    tue,
    wed,
    thu,
    fri,
    sat,
    sun
   FROM public.crosstab('
    SELECT
        t.technician_id::text || ''_'' || ss.start_time::text AS row_id, -- unique row key
        EXTRACT(ISODOW FROM ss.slot_date)::int AS day_of_week,          -- 1=Mon...7=Sun
        CASE
            WHEN ot.order_id IS NOT NULL AND ot.assignment_status = ''ASSIGNED'' THEN ''BOOKED''
            WHEN ts.is_available = true THEN ''AVAILABLE''
            ELSE ''UNAVAILABLE''
        END AS slot_status
    FROM public.service_slots ss
    JOIN public.technician_slots ts ON ss.slot_id = ts.slot_id
    JOIN public.technicians t ON ts.technician_id = t.technician_id
    LEFT JOIN public.order_technicians ot ON ts.technician_id = ot.technician_id AND ss.slot_id = ot.slot_id
    WHERE ss.slot_date BETWEEN CURRENT_DATE AND CURRENT_DATE + INTERVAL ''6 days''
    ORDER BY row_id, day_of_week
    '::text, ' VALUES (1),(2),(3),(4),(5),(6),(7) '::text) pivot_table(row_id text, mon text, tue text, wed text, thu text, fri text, sat text, sun text);


--
-- Name: technician_weekly_calendar_view; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_weekly_calendar_view AS
 SELECT split_part(p.row_id, '_'::text, 1) AS technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    split_part(p.row_id, '_'::text, 2) AS slot_time,
    p.mon,
    p.tue,
    p.wed,
    p.thu,
    p.fri,
    p.sat,
    p.sun
   FROM ((public.technician_weekly_calendar p
     JOIN public.technicians t ON (((t.technician_id)::text = split_part(p.row_id, '_'::text, 1))))
     JOIN public.users u ON ((u.id = t.user_id)))
  ORDER BY (concat_ws(' '::text, u.name, u.last_name)), (split_part(p.row_id, '_'::text, 2));


--
-- Name: technician_weekly_schedule; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_weekly_schedule AS
 SELECT t.technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    u.email AS technician_email,
    u.phone AS technician_phone,
    t.rating,
    t.jobs_completed,
    t.verified,
    ss.slot_date,
    EXTRACT(isodow FROM ss.slot_date) AS day_of_week,
    ss.start_time,
    ss.end_time,
    ss.duration_minutes,
        CASE
            WHEN ((ot.order_id IS NOT NULL) AND ((ot.assignment_status)::text = 'ASSIGNED'::text)) THEN 'BOOKED'::text
            WHEN (ts.is_available = true) THEN 'AVAILABLE'::text
            ELSE 'UNAVAILABLE'::text
        END AS slot_status,
    ot.order_id,
    o.status AS order_status,
    o.contact_name,
    o.contact_phone,
    i.invoice_number,
    i.status AS invoice_status
   FROM ((((((public.service_slots ss
     JOIN public.technician_slots ts ON ((ss.slot_id = ts.slot_id)))
     JOIN public.technicians t ON ((ts.technician_id = t.technician_id)))
     JOIN public.users u ON ((t.user_id = u.id)))
     LEFT JOIN public.order_technicians ot ON (((ts.technician_id = ot.technician_id) AND (ss.slot_id = ot.slot_id))))
     LEFT JOIN public.orders o ON ((ot.order_id = o.order_id)))
     LEFT JOIN public.invoices i ON ((o.order_id = i.order_id)))
  ORDER BY t.technician_id, ss.slot_date, ss.start_time;


--
-- Name: technician_weekly_summary; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.technician_weekly_summary AS
 SELECT t.technician_id,
    concat_ws(' '::text, u.name, u.last_name) AS technician_name,
    count(*) FILTER (WHERE ((ot.order_id IS NOT NULL) AND ((ot.assignment_status)::text = 'ASSIGNED'::text) AND (ts.is_active = true))) AS total_booked,
    count(*) FILTER (WHERE ((ot.order_id IS NULL) AND (ts.is_available = true) AND (ts.is_active = true))) AS total_available,
    count(*) FILTER (WHERE ((ts.is_available = false) OR (ts.is_active = false))) AS total_unavailable
   FROM ((((public.service_slots ss
     JOIN public.technician_slots ts ON ((ss.slot_id = ts.slot_id)))
     JOIN public.technicians t ON ((ts.technician_id = t.technician_id)))
     JOIN public.users u ON ((u.id = t.user_id)))
     LEFT JOIN public.order_technicians ot ON (((ts.technician_id = ot.technician_id) AND (ss.slot_id = ot.slot_id))))
  WHERE ((ss.slot_date >= CURRENT_DATE) AND (ss.slot_date <= (CURRENT_DATE + '6 days'::interval)))
  GROUP BY t.technician_id, u.name, u.last_name
  ORDER BY u.name, u.last_name;


--
-- Name: wallet_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wallet_transactions (
    transaction_id uuid DEFAULT gen_random_uuid() NOT NULL,
    wallet_id uuid NOT NULL,
    transaction_type character varying(20) NOT NULL,
    amount numeric(12,2) NOT NULL,
    reference_type character varying(50),
    reference_id uuid,
    status character varying(20) DEFAULT 'SUCCESS'::character varying,
    remarks text,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: wallet_withdrawals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wallet_withdrawals (
    withdrawal_id uuid DEFAULT gen_random_uuid() NOT NULL,
    wallet_id uuid NOT NULL,
    amount numeric(12,2) NOT NULL,
    payment_method character varying(50),
    payment_reference text,
    status character varying(20) DEFAULT 'PENDING'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: wallets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wallets (
    wallet_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    balance numeric(12,2) DEFAULT 0,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: restore_audit; Type: TABLE; Schema: recyclebin; Owner: -
--

CREATE TABLE recyclebin.restore_audit (
    audit_id bigint NOT NULL,
    old_id uuid NOT NULL,
    new_id uuid NOT NULL,
    old_email text,
    new_email text,
    old_username text,
    new_username text,
    restored_at timestamp with time zone DEFAULT now(),
    restored_by text DEFAULT CURRENT_USER,
    conflict_note text,
    is_active boolean DEFAULT false,
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: restore_audit_audit_id_seq; Type: SEQUENCE; Schema: recyclebin; Owner: -
--

CREATE SEQUENCE recyclebin.restore_audit_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: restore_audit_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: recyclebin; Owner: -
--

ALTER SEQUENCE recyclebin.restore_audit_audit_id_seq OWNED BY recyclebin.restore_audit.audit_id;


--
-- Name: users_deleted; Type: TABLE; Schema: recyclebin; Owner: -
--

CREATE TABLE recyclebin.users_deleted (
    id uuid,
    name character varying(191),
    last_name character varying(191),
    username character varying(191),
    photo character varying(191),
    role_id uuid,
    is_customer boolean,
    mobile_verified_at timestamp without time zone,
    email character varying(191),
    is_verified boolean,
    verify_code character varying(191),
    email_verified_at timestamp without time zone,
    password character varying(191),
    notification_preference character varying(191),
    is_active boolean,
    avatar character varying(191),
    image character varying(255),
    slug character varying(191),
    phone character varying(191),
    date_of_birth date,
    description text,
    secret_login boolean,
    lang_code character varying(191),
    currency_id uuid,
    currency_code character varying(191),
    commision_type_id integer,
    commision_rate real,
    remember_token character varying(100),
    created_at timestamp without time zone,
    updated_at timestamp without time zone,
    others text,
    deleted_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    deleted_by text,
    deleted_reason text
);


--
-- Name: restore_audit audit_id; Type: DEFAULT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.restore_audit ALTER COLUMN audit_id SET DEFAULT nextval('audit.restore_audit_audit_id_seq'::regclass);


--
-- Name: restore_audit audit_id; Type: DEFAULT; Schema: recyclebin; Owner: -
--

ALTER TABLE ONLY recyclebin.restore_audit ALTER COLUMN audit_id SET DEFAULT nextval('recyclebin.restore_audit_audit_id_seq'::regclass);


--
-- Name: permissions permissions_permission_name_key; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.permissions
    ADD CONSTRAINT permissions_permission_name_key UNIQUE (permission_name);


--
-- Name: permissions permissions_pkey; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.permissions
    ADD CONSTRAINT permissions_pkey PRIMARY KEY (permission_id);


--
-- Name: restore_audit restore_audit_pkey; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.restore_audit
    ADD CONSTRAINT restore_audit_pkey PRIMARY KEY (audit_id);


--
-- Name: role_has_permissions role_has_permissions_pkey; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.role_has_permissions
    ADD CONSTRAINT role_has_permissions_pkey PRIMARY KEY (id);


--
-- Name: roles roles_pkey; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.roles
    ADD CONSTRAINT roles_pkey PRIMARY KEY (role_id);


--
-- Name: roles roles_role_name_key; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.roles
    ADD CONSTRAINT roles_role_name_key UNIQUE (role_name);


--
-- Name: role_has_permissions uq_role_permission; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.role_has_permissions
    ADD CONSTRAINT uq_role_permission UNIQUE (role_id, permission_id);


--
-- Name: user_roles uq_user_role; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.user_roles
    ADD CONSTRAINT uq_user_role UNIQUE (user_id, role_id);


--
-- Name: user_roles user_roles_pkey; Type: CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.user_roles
    ADD CONSTRAINT user_roles_pkey PRIMARY KEY (id);


--
-- Name: appliance_categories appliance_categories_category_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.appliance_categories
    ADD CONSTRAINT appliance_categories_category_name_key UNIQUE (category_name);


--
-- Name: appliance_categories appliance_categories_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.appliance_categories
    ADD CONSTRAINT appliance_categories_pkey PRIMARY KEY (category_id);


--
-- Name: appliances appliances_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.appliances
    ADD CONSTRAINT appliances_pkey PRIMARY KEY (appliance_id);


--
-- Name: brand_appliances brand_appliances_brand_id_appliance_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brand_appliances
    ADD CONSTRAINT brand_appliances_brand_id_appliance_id_key UNIQUE (brand_id, appliance_id);


--
-- Name: brand_appliances brand_appliances_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brand_appliances
    ADD CONSTRAINT brand_appliances_pkey PRIMARY KEY (id);


--
-- Name: brands brands_brand_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brands
    ADD CONSTRAINT brands_brand_name_key UNIQUE (brand_name);


--
-- Name: brands brands_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brands
    ADD CONSTRAINT brands_pkey PRIMARY KEY (brand_id);


--
-- Name: cancellation_policies cancellation_policies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cancellation_policies
    ADD CONSTRAINT cancellation_policies_pkey PRIMARY KEY (policy_id);


--
-- Name: cashback_rewards cashback_rewards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cashback_rewards
    ADD CONSTRAINT cashback_rewards_pkey PRIMARY KEY (cashback_id);


--
-- Name: coupon_allowed_users coupon_allowed_users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_allowed_users
    ADD CONSTRAINT coupon_allowed_users_pkey PRIMARY KEY (id);


--
-- Name: coupons coupons_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_code_key UNIQUE (code);


--
-- Name: coupons coupons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (coupon_id);


--
-- Name: dead_letter_sms dead_letter_sms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dead_letter_sms
    ADD CONSTRAINT dead_letter_sms_pkey PRIMARY KEY (id);


--
-- Name: gateway_device_status gateway_device_status_device_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gateway_device_status
    ADD CONSTRAINT gateway_device_status_device_id_key UNIQUE (device_id);


--
-- Name: gateway_device_status gateway_device_status_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gateway_device_status
    ADD CONSTRAINT gateway_device_status_pkey PRIMARY KEY (id);


--
-- Name: invoice_items invoice_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT invoice_items_pkey PRIMARY KEY (invoice_item_id);


--
-- Name: invoices invoices_invoice_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_invoice_number_key UNIQUE (invoice_number);


--
-- Name: invoices invoices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_pkey PRIMARY KEY (invoice_id);


--
-- Name: order_slots order_slots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_slots
    ADD CONSTRAINT order_slots_pkey PRIMARY KEY (order_slot_id);


--
-- Name: order_technicians order_technicians_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_technicians
    ADD CONSTRAINT order_technicians_pkey PRIMARY KEY (order_technician_id);


--
-- Name: order_tips order_tips_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_tips
    ADD CONSTRAINT order_tips_pkey PRIMARY KEY (tip_id);


--
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);


--
-- Name: referral_coupons referral_coupons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_coupons
    ADD CONSTRAINT referral_coupons_pkey PRIMARY KEY (referral_id);


--
-- Name: referral_earnings referral_earnings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_earnings
    ADD CONSTRAINT referral_earnings_pkey PRIMARY KEY (earning_id);


--
-- Name: service_process_steps service_process_steps_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_process_steps
    ADD CONSTRAINT service_process_steps_pkey PRIMARY KEY (step_id);


--
-- Name: service_rate_cards service_rate_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_rate_cards
    ADD CONSTRAINT service_rate_cards_pkey PRIMARY KEY (rate_card_id);


--
-- Name: service_reviews service_reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_reviews
    ADD CONSTRAINT service_reviews_pkey PRIMARY KEY (review_id);


--
-- Name: service_slots service_slots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_slots
    ADD CONSTRAINT service_slots_pkey PRIMARY KEY (slot_id);


--
-- Name: service_warranty service_warranty_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_warranty
    ADD CONSTRAINT service_warranty_pkey PRIMARY KEY (warranty_id);


--
-- Name: services services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_pkey PRIMARY KEY (service_id);


--
-- Name: sms_delivery_log sms_delivery_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sms_delivery_log
    ADD CONSTRAINT sms_delivery_log_pkey PRIMARY KEY (id);


--
-- Name: technician_slots technician_slots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technician_slots
    ADD CONSTRAINT technician_slots_pkey PRIMARY KEY (technician_slot_id);


--
-- Name: technicians technicians_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technicians
    ADD CONSTRAINT technicians_pkey PRIMARY KEY (technician_id);


--
-- Name: appliances uq_category_appliance; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.appliances
    ADD CONSTRAINT uq_category_appliance UNIQUE (category_id, appliance_name);


--
-- Name: order_slots uq_order_slot; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_slots
    ADD CONSTRAINT uq_order_slot UNIQUE (order_id, slot_id);


--
-- Name: order_technicians uq_order_tech; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_technicians
    ADD CONSTRAINT uq_order_tech UNIQUE (order_id, technician_id, slot_id);


--
-- Name: service_rate_cards uq_rate_card; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_rate_cards
    ADD CONSTRAINT uq_rate_card UNIQUE (service_id, appliance_id);


--
-- Name: service_slots uq_slot; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_slots
    ADD CONSTRAINT uq_slot UNIQUE (slot_date, start_time, end_time);


--
-- Name: technician_slots uq_tech_slot; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technician_slots
    ADD CONSTRAINT uq_tech_slot UNIQUE (technician_id, slot_id);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_phone_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_phone_key UNIQUE (phone);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- Name: wallet_transactions wallet_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallet_transactions
    ADD CONSTRAINT wallet_transactions_pkey PRIMARY KEY (transaction_id);


--
-- Name: wallet_withdrawals wallet_withdrawals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallet_withdrawals
    ADD CONSTRAINT wallet_withdrawals_pkey PRIMARY KEY (withdrawal_id);


--
-- Name: wallets wallets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallets
    ADD CONSTRAINT wallets_pkey PRIMARY KEY (wallet_id);


--
-- Name: wallets wallets_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallets
    ADD CONSTRAINT wallets_user_id_key UNIQUE (user_id);


--
-- Name: restore_audit restore_audit_pkey; Type: CONSTRAINT; Schema: recyclebin; Owner: -
--

ALTER TABLE ONLY recyclebin.restore_audit
    ADD CONSTRAINT restore_audit_pkey PRIMARY KEY (audit_id);


--
-- Name: idx_role_permissions_permission_id; Type: INDEX; Schema: audit; Owner: -
--

CREATE INDEX idx_role_permissions_permission_id ON audit.role_has_permissions USING btree (permission_id);


--
-- Name: idx_role_permissions_role_id; Type: INDEX; Schema: audit; Owner: -
--

CREATE INDEX idx_role_permissions_role_id ON audit.role_has_permissions USING btree (role_id);


--
-- Name: idx_user_roles_role_id; Type: INDEX; Schema: audit; Owner: -
--

CREATE INDEX idx_user_roles_role_id ON audit.user_roles USING btree (role_id);


--
-- Name: idx_user_roles_user_id; Type: INDEX; Schema: audit; Owner: -
--

CREATE INDEX idx_user_roles_user_id ON audit.user_roles USING btree (user_id);


--
-- Name: idx_dead_letter_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_dead_letter_created ON public.dead_letter_sms USING btree (created_at);


--
-- Name: idx_delivery_log_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_delivery_log_created ON public.sms_delivery_log USING btree (created_at);


--
-- Name: idx_delivery_log_message; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_delivery_log_message ON public.sms_delivery_log USING btree (message_id);


--
-- Name: idx_device_status_device_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_device_status_device_id ON public.gateway_device_status USING btree (device_id);


--
-- Name: idx_device_status_online_health; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_device_status_online_health ON public.gateway_device_status USING btree (is_online, health_score DESC);


--
-- Name: slot_management_view _RETURN; Type: RULE; Schema: public; Owner: -
--

CREATE OR REPLACE VIEW public.slot_management_view AS
 SELECT ss.slot_id,
    ss.slot_date,
    ss.start_time,
    ss.end_time,
    ss.duration_minutes,
    ss.max_bookings,
    ss.is_online_payment_only,
    ss.is_active,
    count(os.order_id) AS booked_count,
    (ss.max_bookings - count(os.order_id)) AS available_spots
   FROM (public.service_slots ss
     LEFT JOIN public.order_slots os ON (((ss.slot_id = os.slot_id) AND ((os.booking_status)::text = 'BOOKED'::text))))
  GROUP BY ss.slot_id;


--
-- Name: order_technicians trg_prevent_overlapping_bookings; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_prevent_overlapping_bookings BEFORE INSERT OR UPDATE ON public.order_technicians FOR EACH ROW EXECUTE FUNCTION public.prevent_overlapping_bookings();


--
-- Name: role_has_permissions fk_permission; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.role_has_permissions
    ADD CONSTRAINT fk_permission FOREIGN KEY (permission_id) REFERENCES audit.permissions(permission_id) ON DELETE CASCADE;


--
-- Name: role_has_permissions fk_role; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.role_has_permissions
    ADD CONSTRAINT fk_role FOREIGN KEY (role_id) REFERENCES audit.roles(role_id) ON DELETE CASCADE;


--
-- Name: user_roles fk_role; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.user_roles
    ADD CONSTRAINT fk_role FOREIGN KEY (role_id) REFERENCES audit.roles(role_id) ON DELETE CASCADE;


--
-- Name: user_roles fk_user; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.user_roles
    ADD CONSTRAINT fk_user FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: permissions permissions_created_by_user_id_fkey; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.permissions
    ADD CONSTRAINT permissions_created_by_user_id_fkey FOREIGN KEY (created_by_user_id) REFERENCES public.users(id);


--
-- Name: permissions permissions_updated_by_user_id_fkey; Type: FK CONSTRAINT; Schema: audit; Owner: -
--

ALTER TABLE ONLY audit.permissions
    ADD CONSTRAINT permissions_updated_by_user_id_fkey FOREIGN KEY (updated_by_user_id) REFERENCES public.users(id);


--
-- Name: appliances appliances_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.appliances
    ADD CONSTRAINT appliances_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.appliance_categories(category_id) ON DELETE CASCADE;


--
-- Name: brand_appliances brand_appliances_appliance_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brand_appliances
    ADD CONSTRAINT brand_appliances_appliance_id_fkey FOREIGN KEY (appliance_id) REFERENCES public.appliances(appliance_id) ON DELETE CASCADE;


--
-- Name: brand_appliances brand_appliances_brand_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.brand_appliances
    ADD CONSTRAINT brand_appliances_brand_id_fkey FOREIGN KEY (brand_id) REFERENCES public.brands(brand_id) ON DELETE CASCADE;


--
-- Name: cashback_rewards cashback_rewards_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cashback_rewards
    ADD CONSTRAINT cashback_rewards_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: cashback_rewards cashback_rewards_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cashback_rewards
    ADD CONSTRAINT cashback_rewards_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: coupon_allowed_users coupon_allowed_users_coupon_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_allowed_users
    ADD CONSTRAINT coupon_allowed_users_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES public.coupons(coupon_id) ON DELETE CASCADE;


--
-- Name: coupon_allowed_users coupon_allowed_users_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_allowed_users
    ADD CONSTRAINT coupon_allowed_users_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: invoice_items invoice_items_invoice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT invoice_items_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.invoices(invoice_id) ON DELETE CASCADE;


--
-- Name: invoice_items invoice_items_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT invoice_items_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(service_id) ON DELETE CASCADE;


--
-- Name: invoices invoices_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: order_slots order_slots_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_slots
    ADD CONSTRAINT order_slots_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: order_slots order_slots_slot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_slots
    ADD CONSTRAINT order_slots_slot_id_fkey FOREIGN KEY (slot_id) REFERENCES public.service_slots(slot_id) ON DELETE CASCADE;


--
-- Name: order_technicians order_technicians_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_technicians
    ADD CONSTRAINT order_technicians_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: order_technicians order_technicians_slot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_technicians
    ADD CONSTRAINT order_technicians_slot_id_fkey FOREIGN KEY (slot_id) REFERENCES public.service_slots(slot_id) ON DELETE CASCADE;


--
-- Name: order_technicians order_technicians_technician_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_technicians
    ADD CONSTRAINT order_technicians_technician_id_fkey FOREIGN KEY (technician_id) REFERENCES public.technicians(technician_id) ON DELETE CASCADE;


--
-- Name: order_tips order_tips_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.order_tips
    ADD CONSTRAINT order_tips_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: orders orders_applied_coupon_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_applied_coupon_id_fkey FOREIGN KEY (applied_coupon_id) REFERENCES public.coupons(coupon_id);


--
-- Name: orders orders_cancellation_policy_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_cancellation_policy_id_fkey FOREIGN KEY (cancellation_policy_id) REFERENCES public.cancellation_policies(policy_id);


--
-- Name: orders orders_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: payments payments_invoice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.invoices(invoice_id) ON DELETE CASCADE;


--
-- Name: referral_coupons referral_coupons_coupon_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_coupons
    ADD CONSTRAINT referral_coupons_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES public.coupons(coupon_id) ON DELETE CASCADE;


--
-- Name: referral_coupons referral_coupons_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_coupons
    ADD CONSTRAINT referral_coupons_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE SET NULL;


--
-- Name: referral_coupons referral_coupons_referred_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_coupons
    ADD CONSTRAINT referral_coupons_referred_user_id_fkey FOREIGN KEY (referred_user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: referral_coupons referral_coupons_referrer_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_coupons
    ADD CONSTRAINT referral_coupons_referrer_user_id_fkey FOREIGN KEY (referrer_user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: referral_earnings referral_earnings_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_earnings
    ADD CONSTRAINT referral_earnings_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- Name: referral_earnings referral_earnings_referral_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_earnings
    ADD CONSTRAINT referral_earnings_referral_id_fkey FOREIGN KEY (referral_id) REFERENCES public.referral_coupons(referral_id) ON DELETE CASCADE;


--
-- Name: referral_earnings referral_earnings_referrer_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.referral_earnings
    ADD CONSTRAINT referral_earnings_referrer_user_id_fkey FOREIGN KEY (referrer_user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: service_process_steps service_process_steps_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_process_steps
    ADD CONSTRAINT service_process_steps_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(service_id) ON DELETE CASCADE;


--
-- Name: service_rate_cards service_rate_cards_appliance_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_rate_cards
    ADD CONSTRAINT service_rate_cards_appliance_id_fkey FOREIGN KEY (appliance_id) REFERENCES public.appliances(appliance_id) ON DELETE CASCADE;


--
-- Name: service_rate_cards service_rate_cards_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_rate_cards
    ADD CONSTRAINT service_rate_cards_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(service_id) ON DELETE CASCADE;


--
-- Name: service_reviews service_reviews_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_reviews
    ADD CONSTRAINT service_reviews_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(service_id) ON DELETE CASCADE;


--
-- Name: service_reviews service_reviews_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_reviews
    ADD CONSTRAINT service_reviews_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: service_warranty service_warranty_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.service_warranty
    ADD CONSTRAINT service_warranty_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(service_id) ON DELETE CASCADE;


--
-- Name: services services_appliance_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_appliance_id_fkey FOREIGN KEY (appliance_id) REFERENCES public.appliances(appliance_id) ON DELETE CASCADE;


--
-- Name: technician_slots technician_slots_slot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technician_slots
    ADD CONSTRAINT technician_slots_slot_id_fkey FOREIGN KEY (slot_id) REFERENCES public.service_slots(slot_id) ON DELETE CASCADE;


--
-- Name: technician_slots technician_slots_technician_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technician_slots
    ADD CONSTRAINT technician_slots_technician_id_fkey FOREIGN KEY (technician_id) REFERENCES public.technicians(technician_id) ON DELETE CASCADE;


--
-- Name: technicians technicians_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.technicians
    ADD CONSTRAINT technicians_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: wallet_transactions wallet_transactions_wallet_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallet_transactions
    ADD CONSTRAINT wallet_transactions_wallet_id_fkey FOREIGN KEY (wallet_id) REFERENCES public.wallets(wallet_id) ON DELETE CASCADE;


--
-- Name: wallet_withdrawals wallet_withdrawals_wallet_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallet_withdrawals
    ADD CONSTRAINT wallet_withdrawals_wallet_id_fkey FOREIGN KEY (wallet_id) REFERENCES public.wallets(wallet_id) ON DELETE CASCADE;


--
-- Name: wallets wallets_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wallets
    ADD CONSTRAINT wallets_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: banners; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.banners (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title character varying(255),
    description character varying(500),
    image_path character varying(255) NOT NULL,
    link_url character varying(255),
    display_order integer DEFAULT 0,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);

--
-- Name: banners banners_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.banners
    ADD CONSTRAINT banners_pkey PRIMARY KEY (id);

-- Seed data for banners
INSERT INTO public.banners (id, title, description, image_path, link_url, display_order, is_active)
VALUES 
    ('11111111-1111-1111-1111-111111111111', 'Find trusted professionals near you', 'Book grooming, cleaning, repairs and more with transparent pricing.', '/images/banners/banner1.svg', '/', 1, true),
    ('22222222-2222-2222-2222-222222222222', 'Secure payments and insured partners', 'We vet and insure professionals so you can relax.', '/images/banners/banner2.svg', '/', 2, true),
    ('33333333-3333-3333-3333-333333333333', '24/7 support and easy rescheduling', 'Manage bookings and get help whenever you need it.', '/images/banners/banner3.svg', '/', 3, true);


--
-- PostgreSQL database dump complete
--

\unrestrict CCFSIsSWwRdFiLzaZBNb0qVicMEDUUP30av0LYcV7IDJdjhHDo2g34a6anzeeXT

