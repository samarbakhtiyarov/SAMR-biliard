--
-- PostgreSQL database dump
--

\restrict t2h55aQhYLh61RUA7GYBBgtNp0qY7D9rnnWuQMftHpR2Dmepbysdf6QYZKDmDR0

-- Dumped from database version 18.7 (Ubuntu 18.7-0ubuntu0.26.04.1)
-- Dumped by pg_dump version 18.7 (Ubuntu 18.7-0ubuntu0.26.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.audit_logs (
    id integer NOT NULL,
    club_id integer,
    user_id integer,
    user_name character varying(120) NOT NULL,
    user_role character varying(24) NOT NULL,
    action character varying(80) NOT NULL,
    details text NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.audit_logs OWNER TO billiard;

--
-- Name: audit_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.audit_logs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.audit_logs_id_seq OWNER TO billiard;

--
-- Name: audit_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.audit_logs_id_seq OWNED BY public.audit_logs.id;


--
-- Name: backup_config; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.backup_config (
    id integer NOT NULL,
    telegram_bot_token character varying(255) NOT NULL,
    telegram_chat_id character varying(64) NOT NULL,
    auto_backup_enabled boolean NOT NULL,
    backup_sync_key character varying(128) NOT NULL,
    last_backup_at timestamp without time zone,
    last_backup_status character varying(255) NOT NULL
);


ALTER TABLE public.backup_config OWNER TO billiard;

--
-- Name: backup_config_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.backup_config_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.backup_config_id_seq OWNER TO billiard;

--
-- Name: backup_config_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.backup_config_id_seq OWNED BY public.backup_config.id;


--
-- Name: bar_categories; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.bar_categories (
    id integer NOT NULL,
    club_id integer NOT NULL,
    name character varying(80) NOT NULL,
    image_url character varying(255)
);


ALTER TABLE public.bar_categories OWNER TO billiard;

--
-- Name: bar_categories_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.bar_categories_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bar_categories_id_seq OWNER TO billiard;

--
-- Name: bar_categories_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.bar_categories_id_seq OWNED BY public.bar_categories.id;


--
-- Name: bar_items; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.bar_items (
    id integer NOT NULL,
    club_id integer NOT NULL,
    category_id integer NOT NULL,
    name character varying(120) NOT NULL,
    group_name character varying(120),
    variant_label character varying(60),
    image_url character varying(255),
    cost_price double precision NOT NULL,
    price double precision NOT NULL,
    stock_qty integer NOT NULL,
    min_stock integer NOT NULL,
    is_active boolean NOT NULL
);


ALTER TABLE public.bar_items OWNER TO billiard;

--
-- Name: bar_items_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.bar_items_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bar_items_id_seq OWNER TO billiard;

--
-- Name: bar_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.bar_items_id_seq OWNED BY public.bar_items.id;


--
-- Name: billiard_tables; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.billiard_tables (
    id integer NOT NULL,
    club_id integer NOT NULL,
    name character varying(64) NOT NULL,
    table_type character varying(32) NOT NULL,
    tariff_id integer NOT NULL,
    status character varying(24) NOT NULL,
    relay_url character varying(255),
    relay_channel integer NOT NULL,
    tuya_device_id character varying(100),
    tuya_switch_code character varying(40) NOT NULL,
    light_on boolean NOT NULL,
    sort_order integer NOT NULL
);


ALTER TABLE public.billiard_tables OWNER TO billiard;

--
-- Name: billiard_tables_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.billiard_tables_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.billiard_tables_id_seq OWNER TO billiard;

--
-- Name: billiard_tables_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.billiard_tables_id_seq OWNED BY public.billiard_tables.id;


--
-- Name: billing_config; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.billing_config (
    id integer NOT NULL,
    card_number character varying(32) NOT NULL,
    card_holder character varying(120) NOT NULL,
    click_merchant_id character varying(64) NOT NULL,
    click_service_id character varying(64) NOT NULL,
    click_secret_key character varying(128) NOT NULL,
    payme_merchant_id character varying(64) NOT NULL,
    payme_key character varying(128) NOT NULL,
    tezcheck_token character varying(255) NOT NULL,
    tezcheck_cash_desk_code character varying(64) NOT NULL,
    tezcheck_webhook_secret character varying(128) NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


ALTER TABLE public.billing_config OWNER TO billiard;

--
-- Name: billing_config_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.billing_config_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.billing_config_id_seq OWNER TO billiard;

--
-- Name: billing_config_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.billing_config_id_seq OWNED BY public.billing_config.id;


--
-- Name: cash_expenses; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.cash_expenses (
    id integer NOT NULL,
    club_id integer NOT NULL,
    shift_id integer NOT NULL,
    recorded_by_id integer NOT NULL,
    amount double precision NOT NULL,
    reason character varying(255) NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.cash_expenses OWNER TO billiard;

--
-- Name: cash_expenses_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.cash_expenses_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.cash_expenses_id_seq OWNER TO billiard;

--
-- Name: cash_expenses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.cash_expenses_id_seq OWNED BY public.cash_expenses.id;


--
-- Name: cash_shifts; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.cash_shifts (
    id integer NOT NULL,
    club_id integer NOT NULL,
    opened_by_id integer NOT NULL,
    closed_by_id integer,
    opened_at timestamp without time zone NOT NULL,
    closed_at timestamp without time zone,
    opening_cash double precision NOT NULL,
    closing_cash double precision,
    status character varying(20) NOT NULL,
    notes text
);


ALTER TABLE public.cash_shifts OWNER TO billiard;

--
-- Name: cash_shifts_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.cash_shifts_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.cash_shifts_id_seq OWNER TO billiard;

--
-- Name: cash_shifts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.cash_shifts_id_seq OWNED BY public.cash_shifts.id;


--
-- Name: clubs; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.clubs (
    id integer NOT NULL,
    club_code character varying(5) NOT NULL,
    name character varying(120) NOT NULL,
    owner_phone character varying(32),
    address character varying(255),
    plan_id integer,
    is_active boolean NOT NULL,
    subscription_until timestamp without time zone NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.clubs OWNER TO billiard;

--
-- Name: clubs_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.clubs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.clubs_id_seq OWNER TO billiard;

--
-- Name: clubs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.clubs_id_seq OWNED BY public.clubs.id;


--
-- Name: debt_transactions; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.debt_transactions (
    id integer NOT NULL,
    club_id integer NOT NULL,
    debtor_id integer NOT NULL,
    session_id integer,
    shift_id integer,
    amount double precision NOT NULL,
    tx_type character varying(20) NOT NULL,
    payment_method character varying(24),
    recorded_by_id integer,
    notes text,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.debt_transactions OWNER TO billiard;

--
-- Name: debt_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.debt_transactions_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.debt_transactions_id_seq OWNER TO billiard;

--
-- Name: debt_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.debt_transactions_id_seq OWNED BY public.debt_transactions.id;


--
-- Name: debtors; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.debtors (
    id integer NOT NULL,
    club_id integer NOT NULL,
    full_name character varying(120) NOT NULL,
    phone character varying(32) NOT NULL,
    total_debt double precision NOT NULL,
    status character varying(20) NOT NULL,
    notes text,
    created_by_id integer,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.debtors OWNER TO billiard;

--
-- Name: debtors_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.debtors_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.debtors_id_seq OWNER TO billiard;

--
-- Name: debtors_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.debtors_id_seq OWNED BY public.debtors.id;


--
-- Name: game_sessions; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.game_sessions (
    id integer NOT NULL,
    club_id integer NOT NULL,
    table_id integer NOT NULL,
    shift_id integer,
    started_by_id integer NOT NULL,
    started_at timestamp without time zone NOT NULL,
    ended_at timestamp without time zone,
    mode character varying(24) NOT NULL,
    target_minutes integer,
    status character varying(24) NOT NULL,
    table_amount double precision NOT NULL,
    bar_amount double precision NOT NULL,
    discount_amount double precision NOT NULL,
    total_amount double precision NOT NULL,
    payment_method character varying(24),
    paid_cash double precision NOT NULL,
    paid_card double precision NOT NULL,
    notes text,
    losses_json text NOT NULL
);


ALTER TABLE public.game_sessions OWNER TO billiard;

--
-- Name: game_sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.game_sessions_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.game_sessions_id_seq OWNER TO billiard;

--
-- Name: game_sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.game_sessions_id_seq OWNED BY public.game_sessions.id;


--
-- Name: receipt_config; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.receipt_config (
    id integer NOT NULL,
    club_id integer NOT NULL,
    paper_width character varying(10) NOT NULL,
    auto_open boolean NOT NULL,
    auto_print boolean NOT NULL,
    printer_name character varying(120) NOT NULL,
    header_text character varying(255) NOT NULL,
    footer_text character varying(255) NOT NULL
);


ALTER TABLE public.receipt_config OWNER TO billiard;

--
-- Name: receipt_config_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.receipt_config_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.receipt_config_id_seq OWNER TO billiard;

--
-- Name: receipt_config_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.receipt_config_id_seq OWNED BY public.receipt_config.id;


--
-- Name: relay_logs; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.relay_logs (
    id integer NOT NULL,
    club_id integer NOT NULL,
    table_id integer NOT NULL,
    action character varying(10) NOT NULL,
    trigger character varying(32) NOT NULL,
    success boolean NOT NULL,
    message character varying(255) NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.relay_logs OWNER TO billiard;

--
-- Name: relay_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.relay_logs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.relay_logs_id_seq OWNER TO billiard;

--
-- Name: relay_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.relay_logs_id_seq OWNED BY public.relay_logs.id;


--
-- Name: reservations; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.reservations (
    id integer NOT NULL,
    club_id integer NOT NULL,
    table_id integer NOT NULL,
    customer_name character varying(120) NOT NULL,
    phone character varying(32) NOT NULL,
    reserved_for timestamp without time zone NOT NULL,
    duration_minutes integer NOT NULL,
    prepayment double precision NOT NULL,
    status character varying(24) NOT NULL,
    notes text,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.reservations OWNER TO billiard;

--
-- Name: reservations_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.reservations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.reservations_id_seq OWNER TO billiard;

--
-- Name: reservations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.reservations_id_seq OWNED BY public.reservations.id;


--
-- Name: saas_payments; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.saas_payments (
    id integer NOT NULL,
    club_id integer NOT NULL,
    invoice_code character varying(40) NOT NULL,
    amount double precision NOT NULL,
    months integer NOT NULL,
    days_added integer NOT NULL,
    provider character varying(24) NOT NULL,
    status character varying(20) NOT NULL,
    external_tx_id character varying(120),
    note character varying(255),
    created_at timestamp without time zone NOT NULL,
    paid_at timestamp without time zone,
    payment_url character varying(512)
);


ALTER TABLE public.saas_payments OWNER TO billiard;

--
-- Name: saas_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.saas_payments_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.saas_payments_id_seq OWNER TO billiard;

--
-- Name: saas_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.saas_payments_id_seq OWNED BY public.saas_payments.id;


--
-- Name: saas_plans; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.saas_plans (
    id integer NOT NULL,
    name character varying(80) NOT NULL,
    monthly_price double precision NOT NULL,
    price_per_table double precision NOT NULL,
    max_tables integer NOT NULL,
    max_users integer NOT NULL,
    allow_tuya boolean NOT NULL,
    allow_export boolean NOT NULL,
    description character varying(255),
    is_active boolean NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.saas_plans OWNER TO billiard;

--
-- Name: saas_plans_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.saas_plans_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.saas_plans_id_seq OWNER TO billiard;

--
-- Name: saas_plans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.saas_plans_id_seq OWNED BY public.saas_plans.id;


--
-- Name: session_bar_orders; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.session_bar_orders (
    id integer NOT NULL,
    session_id integer NOT NULL,
    bar_item_id integer NOT NULL,
    quantity integer NOT NULL,
    unit_price double precision NOT NULL,
    total_price double precision NOT NULL,
    ordered_at timestamp without time zone NOT NULL
);


ALTER TABLE public.session_bar_orders OWNER TO billiard;

--
-- Name: session_bar_orders_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.session_bar_orders_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.session_bar_orders_id_seq OWNER TO billiard;

--
-- Name: session_bar_orders_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.session_bar_orders_id_seq OWNED BY public.session_bar_orders.id;


--
-- Name: standalone_bar_sales; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.standalone_bar_sales (
    id integer NOT NULL,
    club_id integer NOT NULL,
    shift_id integer,
    sold_by_id integer NOT NULL,
    items_summary text NOT NULL,
    total_amount double precision NOT NULL,
    payment_method character varying(24) NOT NULL,
    paid_cash double precision NOT NULL,
    paid_card double precision NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.standalone_bar_sales OWNER TO billiard;

--
-- Name: standalone_bar_sales_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.standalone_bar_sales_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.standalone_bar_sales_id_seq OWNER TO billiard;

--
-- Name: standalone_bar_sales_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.standalone_bar_sales_id_seq OWNED BY public.standalone_bar_sales.id;


--
-- Name: stock_movements; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.stock_movements (
    id integer NOT NULL,
    club_id integer NOT NULL,
    bar_item_id integer NOT NULL,
    movement_type character varying(16) NOT NULL,
    quantity integer NOT NULL,
    unit_cost double precision,
    notes text,
    recorded_by_id integer,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.stock_movements OWNER TO billiard;

--
-- Name: stock_movements_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.stock_movements_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.stock_movements_id_seq OWNER TO billiard;

--
-- Name: stock_movements_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.stock_movements_id_seq OWNED BY public.stock_movements.id;


--
-- Name: tariffs; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.tariffs (
    id integer NOT NULL,
    club_id integer NOT NULL,
    name character varying(80) NOT NULL,
    day_rate double precision NOT NULL,
    night_rate double precision NOT NULL,
    day_start_hour integer NOT NULL,
    night_start_hour integer NOT NULL,
    min_minutes integer NOT NULL,
    round_step_minutes integer NOT NULL
);


ALTER TABLE public.tariffs OWNER TO billiard;

--
-- Name: tariffs_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.tariffs_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.tariffs_id_seq OWNER TO billiard;

--
-- Name: tariffs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.tariffs_id_seq OWNED BY public.tariffs.id;


--
-- Name: tuya_config; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.tuya_config (
    id integer NOT NULL,
    club_id integer NOT NULL,
    access_id character varying(120) NOT NULL,
    access_secret character varying(120) NOT NULL,
    region_url character varying(120) NOT NULL,
    is_enabled boolean NOT NULL
);


ALTER TABLE public.tuya_config OWNER TO billiard;

--
-- Name: tuya_config_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.tuya_config_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.tuya_config_id_seq OWNER TO billiard;

--
-- Name: tuya_config_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.tuya_config_id_seq OWNED BY public.tuya_config.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: billiard
--

CREATE TABLE public.users (
    id integer NOT NULL,
    club_id integer,
    username character varying(64) NOT NULL,
    full_name character varying(120) NOT NULL,
    password_hash character varying(255) NOT NULL,
    pin_hash character varying(255),
    role character varying(20) NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp without time zone NOT NULL
);


ALTER TABLE public.users OWNER TO billiard;

--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: billiard
--

CREATE SEQUENCE public.users_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.users_id_seq OWNER TO billiard;

--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: billiard
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: audit_logs id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.audit_logs ALTER COLUMN id SET DEFAULT nextval('public.audit_logs_id_seq'::regclass);


--
-- Name: backup_config id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.backup_config ALTER COLUMN id SET DEFAULT nextval('public.backup_config_id_seq'::regclass);


--
-- Name: bar_categories id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_categories ALTER COLUMN id SET DEFAULT nextval('public.bar_categories_id_seq'::regclass);


--
-- Name: bar_items id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_items ALTER COLUMN id SET DEFAULT nextval('public.bar_items_id_seq'::regclass);


--
-- Name: billiard_tables id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billiard_tables ALTER COLUMN id SET DEFAULT nextval('public.billiard_tables_id_seq'::regclass);


--
-- Name: billing_config id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billing_config ALTER COLUMN id SET DEFAULT nextval('public.billing_config_id_seq'::regclass);


--
-- Name: cash_expenses id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_expenses ALTER COLUMN id SET DEFAULT nextval('public.cash_expenses_id_seq'::regclass);


--
-- Name: cash_shifts id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_shifts ALTER COLUMN id SET DEFAULT nextval('public.cash_shifts_id_seq'::regclass);


--
-- Name: clubs id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.clubs ALTER COLUMN id SET DEFAULT nextval('public.clubs_id_seq'::regclass);


--
-- Name: debt_transactions id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions ALTER COLUMN id SET DEFAULT nextval('public.debt_transactions_id_seq'::regclass);


--
-- Name: debtors id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debtors ALTER COLUMN id SET DEFAULT nextval('public.debtors_id_seq'::regclass);


--
-- Name: game_sessions id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions ALTER COLUMN id SET DEFAULT nextval('public.game_sessions_id_seq'::regclass);


--
-- Name: receipt_config id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.receipt_config ALTER COLUMN id SET DEFAULT nextval('public.receipt_config_id_seq'::regclass);


--
-- Name: relay_logs id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.relay_logs ALTER COLUMN id SET DEFAULT nextval('public.relay_logs_id_seq'::regclass);


--
-- Name: reservations id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.reservations ALTER COLUMN id SET DEFAULT nextval('public.reservations_id_seq'::regclass);


--
-- Name: saas_payments id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_payments ALTER COLUMN id SET DEFAULT nextval('public.saas_payments_id_seq'::regclass);


--
-- Name: saas_plans id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_plans ALTER COLUMN id SET DEFAULT nextval('public.saas_plans_id_seq'::regclass);


--
-- Name: session_bar_orders id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.session_bar_orders ALTER COLUMN id SET DEFAULT nextval('public.session_bar_orders_id_seq'::regclass);


--
-- Name: standalone_bar_sales id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.standalone_bar_sales ALTER COLUMN id SET DEFAULT nextval('public.standalone_bar_sales_id_seq'::regclass);


--
-- Name: stock_movements id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.stock_movements ALTER COLUMN id SET DEFAULT nextval('public.stock_movements_id_seq'::regclass);


--
-- Name: tariffs id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tariffs ALTER COLUMN id SET DEFAULT nextval('public.tariffs_id_seq'::regclass);


--
-- Name: tuya_config id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tuya_config ALTER COLUMN id SET DEFAULT nextval('public.tuya_config_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Data for Name: audit_logs; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.audit_logs (id, club_id, user_id, user_name, user_role, action, details, created_at) FROM stdin;
7	2	5	Kassir	cashier	PIN orqali kirish	IP: 95.214.211.44	2026-12-20 19:07:54.869614
8	2	5	Kassir	cashier	O'yin boshlandi	Stol #1 (open)	2026-12-20 19:08:07.105808
9	2	4	Administrator	admin	Tizimga kirish	IP: 95.214.211.44	2026-12-20 19:08:24.692212
10	2	5	Kassir	cashier	PIN orqali kirish	IP: 95.214.211.44	2026-12-20 19:09:43.541239
11	2	5	Kassir	cashier	Partiya yozildi	Stol #1: Java (1 daq · 2,200 so'm)	2026-12-20 19:10:00.579531
12	2	5	Kassir	cashier	O'yin bekor qilindi	Stol #1 (2 daq) — Texnik nosozlik	2026-12-20 19:11:04.452733
13	2	5	Kassir	cashier	O'yin boshlandi	Stol #1 (open)	2026-12-20 19:11:14.919498
14	2	5	Kassir	cashier	O'yin yopildi	Stol #1 — 100 so'm (cash)	2026-12-20 19:11:18.398742
15	2	4	Administrator	admin	Tizimga kirish	IP: 95.214.211.44	2026-12-20 19:16:59.390278
16	2	4	Administrator	admin	Tizimga kirish	IP: 95.214.211.44	2026-12-20 19:21:00.268735
\.


--
-- Data for Name: backup_config; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.backup_config (id, telegram_bot_token, telegram_chat_id, auto_backup_enabled, backup_sync_key, last_backup_at, last_backup_status) FROM stdin;
\.


--
-- Data for Name: bar_categories; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.bar_categories (id, club_id, name, image_url) FROM stdin;
4	2	Salqin ichimliklar	\N
5	2	Choy va Kofe	\N
\.


--
-- Data for Name: bar_items; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.bar_items (id, club_id, category_id, name, group_name, variant_label, image_url, cost_price, price, stock_qty, min_stock, is_active) FROM stdin;
\.


--
-- Data for Name: billiard_tables; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.billiard_tables (id, club_id, name, table_type, tariff_id, status, relay_url, relay_channel, tuya_device_id, tuya_switch_code, light_on, sort_order) FROM stdin;
7	2	Stol #1	russian	4	free	\N	1	\N	switch_1	f	1
\.


--
-- Data for Name: billing_config; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.billing_config (id, card_number, card_holder, click_merchant_id, click_service_id, click_secret_key, payme_merchant_id, payme_key, tezcheck_token, tezcheck_cash_desk_code, tezcheck_webhook_secret, updated_at) FROM stdin;
1	8600 0000 0000 0000	KlubPos Biliard						aps_7etNNJBksbsU1OFV0JGpjcTIh_fN-a4UT9DU1DT-0ZE	cdk_ySxY21zmotFZLnEBJF8AgJtjlOhC		2026-12-20 14:23:32.157673
\.


--
-- Data for Name: cash_expenses; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.cash_expenses (id, club_id, shift_id, recorded_by_id, amount, reason, created_at) FROM stdin;
\.


--
-- Data for Name: cash_shifts; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.cash_shifts (id, club_id, opened_by_id, closed_by_id, opened_at, closed_at, opening_cash, closing_cash, status, notes) FROM stdin;
2	2	5	\N	2026-12-20 19:08:06.967028	\N	0	\N	open	Avtomatik ochilgan smena
\.


--
-- Data for Name: clubs; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.clubs (id, club_code, name, owner_phone, address, plan_id, is_active, subscription_until, created_at) FROM stdin;
2	48770	Samar Biliard	+998916346185	Yakkabag	1	t	2027-06-19 14:06:39.434813	2026-12-20 19:06:39.437551
\.


--
-- Data for Name: debt_transactions; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.debt_transactions (id, club_id, debtor_id, session_id, shift_id, amount, tx_type, payment_method, recorded_by_id, notes, created_at) FROM stdin;
\.


--
-- Data for Name: debtors; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.debtors (id, club_id, full_name, phone, total_debt, status, notes, created_by_id, created_at) FROM stdin;
\.


--
-- Data for Name: game_sessions; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.game_sessions (id, club_id, table_id, shift_id, started_by_id, started_at, ended_at, mode, target_minutes, status, table_amount, bar_amount, discount_amount, total_amount, payment_method, paid_cash, paid_card, notes, losses_json) FROM stdin;
4	2	7	2	5	2026-12-20 19:08:07.03806	2026-12-20 19:11:04.174541	open	\N	cancelled	3400	0	0	0	\N	0	0	Texnik nosozlik	[{"player": "Java", "from": "19:08", "at": "19:10", "ended_iso": "2026-12-20T19:10:00.520578", "minutes": 1, "amount": 2200.0}]
5	2	7	2	5	2026-12-20 19:11:14.785547	2026-12-20 19:11:17.994778	open	\N	completed	100	0	0	100	cash	100	0	\N	[]
\.


--
-- Data for Name: receipt_config; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.receipt_config (id, club_id, paper_width, auto_open, auto_print, printer_name, header_text, footer_text) FROM stdin;
\.


--
-- Data for Name: relay_logs; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.relay_logs (id, club_id, table_id, action, trigger, success, message, created_at) FROM stdin;
5	2	7	ON	session_start	t	Simulyatsiya rejimi: chiroq ON (rele ulanmagan)	2026-12-20 19:08:07.087673
6	2	7	OFF	session_stop	t	Simulyatsiya rejimi: chiroq OFF (rele ulanmagan)	2026-12-20 19:11:04.347037
7	2	7	ON	session_start	t	Simulyatsiya rejimi: chiroq ON (rele ulanmagan)	2026-12-20 19:11:14.854376
8	2	7	OFF	session_stop	t	Simulyatsiya rejimi: chiroq OFF (rele ulanmagan)	2026-12-20 19:11:18.144615
\.


--
-- Data for Name: reservations; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.reservations (id, club_id, table_id, customer_name, phone, reserved_for, duration_minutes, prepayment, status, notes, created_at) FROM stdin;
\.


--
-- Data for Name: saas_payments; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.saas_payments (id, club_id, invoice_code, amount, months, days_added, provider, status, external_tx_id, note, created_at, paid_at, payment_url) FROM stdin;
1	2	INV-48770-E0E590	600000	6	180	tezcheck	rejected	\N	\N	2026-12-20 19:17:35.79977	\N	\N
2	2	INV-48770-FAEA48	600000	6	180	tezcheck	paid	\N	\N	2026-12-20 19:21:09.651356	2026-12-20 14:21:32.573437	\N
3	2	INV-48770-E9D72D	600000	6	180	tezcheck	pending	link_01MA9XQ90DEDF0N484RFZKT1NS	\N	2026-12-20 19:29:34.344117	\N	https://tezcheck.uz/pay/plk_ZEAUQBOA1aylDr99u7W6yvEMMmSIaDw_a--JP2B4WcI
\.


--
-- Data for Name: saas_plans; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.saas_plans (id, name, monthly_price, price_per_table, max_tables, max_users, allow_tuya, allow_export, description, is_active, created_at) FROM stdin;
1	KlubPos Biliard Standart	0	100000	200	100	t	t	Barcha funksiyalar ochiq: har bir stol uchun oyiga 100 000 so'm	t	2026-12-20 18:52:03.811466
\.


--
-- Data for Name: session_bar_orders; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.session_bar_orders (id, session_id, bar_item_id, quantity, unit_price, total_price, ordered_at) FROM stdin;
\.


--
-- Data for Name: standalone_bar_sales; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.standalone_bar_sales (id, club_id, shift_id, sold_by_id, items_summary, total_amount, payment_method, paid_cash, paid_card, created_at) FROM stdin;
\.


--
-- Data for Name: stock_movements; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.stock_movements (id, club_id, bar_item_id, movement_type, quantity, unit_cost, notes, recorded_by_id, created_at) FROM stdin;
\.


--
-- Data for Name: tariffs; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.tariffs (id, club_id, name, day_rate, night_rate, day_start_hour, night_start_hour, min_minutes, round_step_minutes) FROM stdin;
4	2	Samar stoli	50000	70000	8	18	0	1
\.


--
-- Data for Name: tuya_config; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.tuya_config (id, club_id, access_id, access_secret, region_url, is_enabled) FROM stdin;
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: billiard
--

COPY public.users (id, club_id, username, full_name, password_hash, pin_hash, role, is_active, created_at) FROM stdin;
1	\N	superadmin	SuperAdmin	$2b$12$lOZEeGu69ltphiTJYkwo0.SRBgOvY7KIafRl2EJ8AFY93RybEoUse	\N	superadmin	t	2026-12-20 18:52:03.727613
4	2	admin	Administrator	$2b$12$6YvE.2/GkhiF3gztTfLyc.yCMYZ7oE4s3CmRyjCJYj9.IEuhETVKK	\N	admin	t	2026-12-20 19:06:40.177059
5	2	kassir	Kassir	$2b$12$M/M5z.QTIdnUlrGTtZo99.Uxh5mAGmbxl2Ba3E0sJm/5tw7tYQD32	$2b$12$73Kbzq6/1..5BzWGt.Os5uwlTMiaCdRxSi6Z4JTokr46F3bRjnfte	cashier	t	2026-12-20 19:06:40.177066
\.


--
-- Name: audit_logs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.audit_logs_id_seq', 16, true);


--
-- Name: backup_config_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.backup_config_id_seq', 1, false);


--
-- Name: bar_categories_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.bar_categories_id_seq', 5, true);


--
-- Name: bar_items_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.bar_items_id_seq', 8, true);


--
-- Name: billiard_tables_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.billiard_tables_id_seq', 7, true);


--
-- Name: billing_config_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.billing_config_id_seq', 1, true);


--
-- Name: cash_expenses_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.cash_expenses_id_seq', 1, false);


--
-- Name: cash_shifts_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.cash_shifts_id_seq', 2, true);


--
-- Name: clubs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.clubs_id_seq', 2, true);


--
-- Name: debt_transactions_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.debt_transactions_id_seq', 1, false);


--
-- Name: debtors_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.debtors_id_seq', 1, false);


--
-- Name: game_sessions_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.game_sessions_id_seq', 5, true);


--
-- Name: receipt_config_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.receipt_config_id_seq', 1, false);


--
-- Name: relay_logs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.relay_logs_id_seq', 8, true);


--
-- Name: reservations_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.reservations_id_seq', 1, false);


--
-- Name: saas_payments_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.saas_payments_id_seq', 3, true);


--
-- Name: saas_plans_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.saas_plans_id_seq', 1, true);


--
-- Name: session_bar_orders_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.session_bar_orders_id_seq', 1, false);


--
-- Name: standalone_bar_sales_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.standalone_bar_sales_id_seq', 1, false);


--
-- Name: stock_movements_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.stock_movements_id_seq', 1, false);


--
-- Name: tariffs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.tariffs_id_seq', 4, true);


--
-- Name: tuya_config_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.tuya_config_id_seq', 1, false);


--
-- Name: users_id_seq; Type: SEQUENCE SET; Schema: public; Owner: billiard
--

SELECT pg_catalog.setval('public.users_id_seq', 5, true);


--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (id);


--
-- Name: backup_config backup_config_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.backup_config
    ADD CONSTRAINT backup_config_pkey PRIMARY KEY (id);


--
-- Name: bar_categories bar_categories_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_categories
    ADD CONSTRAINT bar_categories_pkey PRIMARY KEY (id);


--
-- Name: bar_items bar_items_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_items
    ADD CONSTRAINT bar_items_pkey PRIMARY KEY (id);


--
-- Name: billiard_tables billiard_tables_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billiard_tables
    ADD CONSTRAINT billiard_tables_pkey PRIMARY KEY (id);


--
-- Name: billing_config billing_config_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billing_config
    ADD CONSTRAINT billing_config_pkey PRIMARY KEY (id);


--
-- Name: cash_expenses cash_expenses_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_expenses
    ADD CONSTRAINT cash_expenses_pkey PRIMARY KEY (id);


--
-- Name: cash_shifts cash_shifts_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_shifts
    ADD CONSTRAINT cash_shifts_pkey PRIMARY KEY (id);


--
-- Name: clubs clubs_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.clubs
    ADD CONSTRAINT clubs_pkey PRIMARY KEY (id);


--
-- Name: debt_transactions debt_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_pkey PRIMARY KEY (id);


--
-- Name: debtors debtors_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debtors
    ADD CONSTRAINT debtors_pkey PRIMARY KEY (id);


--
-- Name: game_sessions game_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions
    ADD CONSTRAINT game_sessions_pkey PRIMARY KEY (id);


--
-- Name: receipt_config receipt_config_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.receipt_config
    ADD CONSTRAINT receipt_config_pkey PRIMARY KEY (id);


--
-- Name: relay_logs relay_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.relay_logs
    ADD CONSTRAINT relay_logs_pkey PRIMARY KEY (id);


--
-- Name: reservations reservations_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.reservations
    ADD CONSTRAINT reservations_pkey PRIMARY KEY (id);


--
-- Name: saas_payments saas_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_payments
    ADD CONSTRAINT saas_payments_pkey PRIMARY KEY (id);


--
-- Name: saas_plans saas_plans_name_key; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_plans
    ADD CONSTRAINT saas_plans_name_key UNIQUE (name);


--
-- Name: saas_plans saas_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_plans
    ADD CONSTRAINT saas_plans_pkey PRIMARY KEY (id);


--
-- Name: session_bar_orders session_bar_orders_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.session_bar_orders
    ADD CONSTRAINT session_bar_orders_pkey PRIMARY KEY (id);


--
-- Name: standalone_bar_sales standalone_bar_sales_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.standalone_bar_sales
    ADD CONSTRAINT standalone_bar_sales_pkey PRIMARY KEY (id);


--
-- Name: stock_movements stock_movements_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.stock_movements
    ADD CONSTRAINT stock_movements_pkey PRIMARY KEY (id);


--
-- Name: tariffs tariffs_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tariffs
    ADD CONSTRAINT tariffs_pkey PRIMARY KEY (id);


--
-- Name: tuya_config tuya_config_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tuya_config
    ADD CONSTRAINT tuya_config_pkey PRIMARY KEY (id);


--
-- Name: bar_categories uq_club_bar_cat; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_categories
    ADD CONSTRAINT uq_club_bar_cat UNIQUE (club_id, name);


--
-- Name: billiard_tables uq_club_table_name; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billiard_tables
    ADD CONSTRAINT uq_club_table_name UNIQUE (club_id, name);


--
-- Name: tariffs uq_club_tariff_name; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tariffs
    ADD CONSTRAINT uq_club_tariff_name UNIQUE (club_id, name);


--
-- Name: users uq_club_username; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uq_club_username UNIQUE (club_id, username);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: ix_audit_logs_action; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_audit_logs_action ON public.audit_logs USING btree (action);


--
-- Name: ix_audit_logs_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_audit_logs_club_id ON public.audit_logs USING btree (club_id);


--
-- Name: ix_audit_logs_created_at; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_audit_logs_created_at ON public.audit_logs USING btree (created_at);


--
-- Name: ix_audit_logs_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_audit_logs_id ON public.audit_logs USING btree (id);


--
-- Name: ix_backup_config_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_backup_config_id ON public.backup_config USING btree (id);


--
-- Name: ix_bar_categories_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_bar_categories_club_id ON public.bar_categories USING btree (club_id);


--
-- Name: ix_bar_categories_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_bar_categories_id ON public.bar_categories USING btree (id);


--
-- Name: ix_bar_items_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_bar_items_club_id ON public.bar_items USING btree (club_id);


--
-- Name: ix_bar_items_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_bar_items_id ON public.bar_items USING btree (id);


--
-- Name: ix_billiard_tables_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_billiard_tables_club_id ON public.billiard_tables USING btree (club_id);


--
-- Name: ix_billiard_tables_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_billiard_tables_id ON public.billiard_tables USING btree (id);


--
-- Name: ix_billing_config_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_billing_config_id ON public.billing_config USING btree (id);


--
-- Name: ix_cash_expenses_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_expenses_club_id ON public.cash_expenses USING btree (club_id);


--
-- Name: ix_cash_expenses_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_expenses_id ON public.cash_expenses USING btree (id);


--
-- Name: ix_cash_expenses_shift_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_expenses_shift_id ON public.cash_expenses USING btree (shift_id);


--
-- Name: ix_cash_shifts_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_shifts_club_id ON public.cash_shifts USING btree (club_id);


--
-- Name: ix_cash_shifts_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_shifts_id ON public.cash_shifts USING btree (id);


--
-- Name: ix_cash_shifts_status; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_cash_shifts_status ON public.cash_shifts USING btree (status);


--
-- Name: ix_clubs_club_code; Type: INDEX; Schema: public; Owner: billiard
--

CREATE UNIQUE INDEX ix_clubs_club_code ON public.clubs USING btree (club_code);


--
-- Name: ix_clubs_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_clubs_id ON public.clubs USING btree (id);


--
-- Name: ix_debt_transactions_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debt_transactions_club_id ON public.debt_transactions USING btree (club_id);


--
-- Name: ix_debt_transactions_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debt_transactions_id ON public.debt_transactions USING btree (id);


--
-- Name: ix_debt_transactions_shift_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debt_transactions_shift_id ON public.debt_transactions USING btree (shift_id);


--
-- Name: ix_debt_transactions_tx_type; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debt_transactions_tx_type ON public.debt_transactions USING btree (tx_type);


--
-- Name: ix_debtors_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debtors_club_id ON public.debtors USING btree (club_id);


--
-- Name: ix_debtors_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debtors_id ON public.debtors USING btree (id);


--
-- Name: ix_debtors_phone; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_debtors_phone ON public.debtors USING btree (phone);


--
-- Name: ix_game_sessions_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_club_id ON public.game_sessions USING btree (club_id);


--
-- Name: ix_game_sessions_ended_at; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_ended_at ON public.game_sessions USING btree (ended_at);


--
-- Name: ix_game_sessions_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_id ON public.game_sessions USING btree (id);


--
-- Name: ix_game_sessions_shift_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_shift_id ON public.game_sessions USING btree (shift_id);


--
-- Name: ix_game_sessions_status; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_status ON public.game_sessions USING btree (status);


--
-- Name: ix_game_sessions_table_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_game_sessions_table_id ON public.game_sessions USING btree (table_id);


--
-- Name: ix_receipt_config_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE UNIQUE INDEX ix_receipt_config_club_id ON public.receipt_config USING btree (club_id);


--
-- Name: ix_receipt_config_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_receipt_config_id ON public.receipt_config USING btree (id);


--
-- Name: ix_relay_logs_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_relay_logs_club_id ON public.relay_logs USING btree (club_id);


--
-- Name: ix_relay_logs_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_relay_logs_id ON public.relay_logs USING btree (id);


--
-- Name: ix_reservations_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_reservations_club_id ON public.reservations USING btree (club_id);


--
-- Name: ix_reservations_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_reservations_id ON public.reservations USING btree (id);


--
-- Name: ix_saas_payments_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_saas_payments_club_id ON public.saas_payments USING btree (club_id);


--
-- Name: ix_saas_payments_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_saas_payments_id ON public.saas_payments USING btree (id);


--
-- Name: ix_saas_payments_invoice_code; Type: INDEX; Schema: public; Owner: billiard
--

CREATE UNIQUE INDEX ix_saas_payments_invoice_code ON public.saas_payments USING btree (invoice_code);


--
-- Name: ix_saas_plans_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_saas_plans_id ON public.saas_plans USING btree (id);


--
-- Name: ix_session_bar_orders_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_session_bar_orders_id ON public.session_bar_orders USING btree (id);


--
-- Name: ix_standalone_bar_sales_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_standalone_bar_sales_club_id ON public.standalone_bar_sales USING btree (club_id);


--
-- Name: ix_standalone_bar_sales_created_at; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_standalone_bar_sales_created_at ON public.standalone_bar_sales USING btree (created_at);


--
-- Name: ix_standalone_bar_sales_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_standalone_bar_sales_id ON public.standalone_bar_sales USING btree (id);


--
-- Name: ix_standalone_bar_sales_shift_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_standalone_bar_sales_shift_id ON public.standalone_bar_sales USING btree (shift_id);


--
-- Name: ix_stock_movements_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_stock_movements_club_id ON public.stock_movements USING btree (club_id);


--
-- Name: ix_stock_movements_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_stock_movements_id ON public.stock_movements USING btree (id);


--
-- Name: ix_tariffs_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_tariffs_club_id ON public.tariffs USING btree (club_id);


--
-- Name: ix_tariffs_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_tariffs_id ON public.tariffs USING btree (id);


--
-- Name: ix_tuya_config_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE UNIQUE INDEX ix_tuya_config_club_id ON public.tuya_config USING btree (club_id);


--
-- Name: ix_tuya_config_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_tuya_config_id ON public.tuya_config USING btree (id);


--
-- Name: ix_users_club_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_users_club_id ON public.users USING btree (club_id);


--
-- Name: ix_users_id; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_users_id ON public.users USING btree (id);


--
-- Name: ix_users_username; Type: INDEX; Schema: public; Owner: billiard
--

CREATE INDEX ix_users_username ON public.users USING btree (username);


--
-- Name: audit_logs audit_logs_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: audit_logs audit_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: bar_categories bar_categories_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_categories
    ADD CONSTRAINT bar_categories_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: bar_items bar_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_items
    ADD CONSTRAINT bar_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.bar_categories(id);


--
-- Name: bar_items bar_items_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.bar_items
    ADD CONSTRAINT bar_items_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: billiard_tables billiard_tables_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billiard_tables
    ADD CONSTRAINT billiard_tables_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: billiard_tables billiard_tables_tariff_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.billiard_tables
    ADD CONSTRAINT billiard_tables_tariff_id_fkey FOREIGN KEY (tariff_id) REFERENCES public.tariffs(id);


--
-- Name: cash_expenses cash_expenses_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_expenses
    ADD CONSTRAINT cash_expenses_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: cash_expenses cash_expenses_recorded_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_expenses
    ADD CONSTRAINT cash_expenses_recorded_by_id_fkey FOREIGN KEY (recorded_by_id) REFERENCES public.users(id);


--
-- Name: cash_expenses cash_expenses_shift_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_expenses
    ADD CONSTRAINT cash_expenses_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.cash_shifts(id);


--
-- Name: cash_shifts cash_shifts_closed_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_shifts
    ADD CONSTRAINT cash_shifts_closed_by_id_fkey FOREIGN KEY (closed_by_id) REFERENCES public.users(id);


--
-- Name: cash_shifts cash_shifts_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_shifts
    ADD CONSTRAINT cash_shifts_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: cash_shifts cash_shifts_opened_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.cash_shifts
    ADD CONSTRAINT cash_shifts_opened_by_id_fkey FOREIGN KEY (opened_by_id) REFERENCES public.users(id);


--
-- Name: clubs clubs_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.clubs
    ADD CONSTRAINT clubs_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.saas_plans(id);


--
-- Name: debt_transactions debt_transactions_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: debt_transactions debt_transactions_debtor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_debtor_id_fkey FOREIGN KEY (debtor_id) REFERENCES public.debtors(id);


--
-- Name: debt_transactions debt_transactions_recorded_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_recorded_by_id_fkey FOREIGN KEY (recorded_by_id) REFERENCES public.users(id);


--
-- Name: debt_transactions debt_transactions_session_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.game_sessions(id);


--
-- Name: debt_transactions debt_transactions_shift_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debt_transactions
    ADD CONSTRAINT debt_transactions_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.cash_shifts(id);


--
-- Name: debtors debtors_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debtors
    ADD CONSTRAINT debtors_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: debtors debtors_created_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.debtors
    ADD CONSTRAINT debtors_created_by_id_fkey FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: game_sessions game_sessions_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions
    ADD CONSTRAINT game_sessions_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: game_sessions game_sessions_shift_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions
    ADD CONSTRAINT game_sessions_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.cash_shifts(id);


--
-- Name: game_sessions game_sessions_started_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions
    ADD CONSTRAINT game_sessions_started_by_id_fkey FOREIGN KEY (started_by_id) REFERENCES public.users(id);


--
-- Name: game_sessions game_sessions_table_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.game_sessions
    ADD CONSTRAINT game_sessions_table_id_fkey FOREIGN KEY (table_id) REFERENCES public.billiard_tables(id);


--
-- Name: receipt_config receipt_config_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.receipt_config
    ADD CONSTRAINT receipt_config_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: relay_logs relay_logs_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.relay_logs
    ADD CONSTRAINT relay_logs_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: relay_logs relay_logs_table_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.relay_logs
    ADD CONSTRAINT relay_logs_table_id_fkey FOREIGN KEY (table_id) REFERENCES public.billiard_tables(id);


--
-- Name: reservations reservations_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.reservations
    ADD CONSTRAINT reservations_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: reservations reservations_table_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.reservations
    ADD CONSTRAINT reservations_table_id_fkey FOREIGN KEY (table_id) REFERENCES public.billiard_tables(id);


--
-- Name: saas_payments saas_payments_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.saas_payments
    ADD CONSTRAINT saas_payments_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: session_bar_orders session_bar_orders_bar_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.session_bar_orders
    ADD CONSTRAINT session_bar_orders_bar_item_id_fkey FOREIGN KEY (bar_item_id) REFERENCES public.bar_items(id);


--
-- Name: session_bar_orders session_bar_orders_session_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.session_bar_orders
    ADD CONSTRAINT session_bar_orders_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.game_sessions(id);


--
-- Name: standalone_bar_sales standalone_bar_sales_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.standalone_bar_sales
    ADD CONSTRAINT standalone_bar_sales_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: standalone_bar_sales standalone_bar_sales_shift_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.standalone_bar_sales
    ADD CONSTRAINT standalone_bar_sales_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.cash_shifts(id);


--
-- Name: standalone_bar_sales standalone_bar_sales_sold_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.standalone_bar_sales
    ADD CONSTRAINT standalone_bar_sales_sold_by_id_fkey FOREIGN KEY (sold_by_id) REFERENCES public.users(id);


--
-- Name: stock_movements stock_movements_bar_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.stock_movements
    ADD CONSTRAINT stock_movements_bar_item_id_fkey FOREIGN KEY (bar_item_id) REFERENCES public.bar_items(id);


--
-- Name: stock_movements stock_movements_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.stock_movements
    ADD CONSTRAINT stock_movements_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: stock_movements stock_movements_recorded_by_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.stock_movements
    ADD CONSTRAINT stock_movements_recorded_by_id_fkey FOREIGN KEY (recorded_by_id) REFERENCES public.users(id);


--
-- Name: tariffs tariffs_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tariffs
    ADD CONSTRAINT tariffs_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: tuya_config tuya_config_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.tuya_config
    ADD CONSTRAINT tuya_config_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- Name: users users_club_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: billiard
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_club_id_fkey FOREIGN KEY (club_id) REFERENCES public.clubs(id);


--
-- PostgreSQL database dump complete
--

\unrestrict t2h55aQhYLh61RUA7GYBBgtNp0qY7D9rnnWuQMftHpR2Dmepbysdf6QYZKDmDR0

