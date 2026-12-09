-- Execute por seções no DBeaver conforme o README. Use a conta master do RDS.
-- A. Conecte-se a postgres em auto-commit. CREATE DATABASE exige execução fora de transação.
-- Os usuários ficam sem login enquanto os privilégios são configurados.
CREATE ROLE register_user NOLOGIN;
CREATE ROLE inventory_user NOLOGIN;
CREATE ROLE sales_user NOLOGIN;
CREATE ROLE payment_user NOLOGIN;

CREATE DATABASE ourcar_shop_register_db TEMPLATE template0 ALLOW_CONNECTIONS false;
REVOKE ALL ON DATABASE ourcar_shop_register_db FROM PUBLIC;
GRANT CONNECT ON DATABASE ourcar_shop_register_db TO register_user;
ALTER DATABASE ourcar_shop_register_db ALLOW_CONNECTIONS true;

CREATE DATABASE ourcar_shop_inventory_db TEMPLATE template0 ALLOW_CONNECTIONS false;
REVOKE ALL ON DATABASE ourcar_shop_inventory_db FROM PUBLIC;
GRANT CONNECT ON DATABASE ourcar_shop_inventory_db TO inventory_user;
ALTER DATABASE ourcar_shop_inventory_db ALLOW_CONNECTIONS true;

CREATE DATABASE ourcar_shop_sales_db TEMPLATE template0 ALLOW_CONNECTIONS false;
REVOKE ALL ON DATABASE ourcar_shop_sales_db FROM PUBLIC;
GRANT CONNECT ON DATABASE ourcar_shop_sales_db TO sales_user;
ALTER DATABASE ourcar_shop_sales_db ALLOW_CONNECTIONS true;

CREATE DATABASE ourcar_shop_payment_db TEMPLATE template0 ALLOW_CONNECTIONS false;
REVOKE ALL ON DATABASE ourcar_shop_payment_db FROM PUBLIC;
GRANT CONNECT ON DATABASE ourcar_shop_payment_db TO payment_user;
ALTER DATABASE ourcar_shop_payment_db ALLOW_CONNECTIONS true;

-- B. Troque a conexão no editor para o database indicado antes de executar cada bloco.
-- USAGE e CREATE no schema public permitem que o serviço rode as próprias migrations.
-- B. register: ourcar_shop_register_db
DO $schema$
BEGIN
    IF current_database() <> 'ourcar_shop_register_db' THEN
        RAISE EXCEPTION 'Selecione a conexão para ourcar_shop_register_db';
    END IF;
    REVOKE ALL ON SCHEMA public FROM PUBLIC;
    GRANT USAGE, CREATE ON SCHEMA public TO register_user;
END;
$schema$;

-- B. inventory: ourcar_shop_inventory_db
DO $schema$
BEGIN
    IF current_database() <> 'ourcar_shop_inventory_db' THEN
        RAISE EXCEPTION 'Selecione a conexão para ourcar_shop_inventory_db';
    END IF;
    REVOKE ALL ON SCHEMA public FROM PUBLIC;
    GRANT USAGE, CREATE ON SCHEMA public TO inventory_user;
END;
$schema$;

-- B. sales: ourcar_shop_sales_db
DO $schema$
BEGIN
    IF current_database() <> 'ourcar_shop_sales_db' THEN
        RAISE EXCEPTION 'Selecione a conexão para ourcar_shop_sales_db';
    END IF;
    REVOKE ALL ON SCHEMA public FROM PUBLIC;
    GRANT USAGE, CREATE ON SCHEMA public TO sales_user;
END;
$schema$;

-- B. payment: ourcar_shop_payment_db
DO $schema$
BEGIN
    IF current_database() <> 'ourcar_shop_payment_db' THEN
        RAISE EXCEPTION 'Selecione a conexão para ourcar_shop_payment_db';
    END IF;
    REVOKE ALL ON SCHEMA public FROM PUBLIC;
    GRANT USAGE, CREATE ON SCHEMA public TO payment_user;
END;
$schema$;

-- C. Volte à conexão postgres. Substitua os quatro placeholders apenas no editor.
-- Use senhas aleatórias e distintas, guardadas no Secrets Manager.
-- Se houver aspas simples na senha, duplique-as dentro do literal SQL.
DO $credentials$
DECLARE
    register_password text := 'SUBSTITUIR_SENHA_REGISTER';
    inventory_password text := 'SUBSTITUIR_SENHA_INVENTORY';
    sales_password text := 'SUBSTITUIR_SENHA_SALES';
    payment_password text := 'SUBSTITUIR_SENHA_PAYMENT';
    service_password text;
BEGIN
    IF current_database() <> 'postgres' THEN
        RAISE EXCEPTION 'Selecione a conexão para postgres';
    END IF;

    FOREACH service_password IN ARRAY ARRAY[register_password, inventory_password, sales_password, payment_password] LOOP
        IF length(service_password) < 20 OR starts_with(service_password, 'SUBSTITUIR_SENHA_') THEN
            RAISE EXCEPTION 'Configure as quatro senhas definitivas antes de habilitar login';
        END IF;
    END LOOP;

    IF (SELECT count(DISTINCT pwd) FROM unnest(ARRAY[register_password, inventory_password, sales_password, payment_password]) AS passwords(pwd)) <> 4 THEN
        RAISE EXCEPTION 'Use quatro senhas distintas';
    END IF;

    PERFORM set_config('password_encryption', 'scram-sha-256', true);
    EXECUTE format('ALTER ROLE %I LOGIN PASSWORD %L', 'register_user', register_password);
    EXECUTE format('ALTER ROLE %I LOGIN PASSWORD %L', 'inventory_user', inventory_password);
    EXECUTE format('ALTER ROLE %I LOGIN PASSWORD %L', 'sales_user', sales_password);
    EXECUTE format('ALTER ROLE %I LOGIN PASSWORD %L', 'payment_user', payment_password);
END;
$credentials$;
