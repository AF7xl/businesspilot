
-- BusinessPilot Step 9G-D5
-- Read-only callback permission inspection.
-- Does not modify any data or tokens.

SELECT
    has_schema_privilege(
        'service_role',
        'public',
        'USAGE'
    ) AS backend_public_schema_access,

    has_table_privilege(
        'service_role',
        'public.pos_oauth_states',
        'SELECT'
    ) AS backend_can_read_states,

    has_table_privilege(
        'service_role',
        'public.pos_connections',
        'INSERT'
    ) AS backend_can_insert_connections,

    has_function_privilege(
        'service_role',
        'public.finalize_loyverse_connection(text,text,text,integer)',
        'EXECUTE'
    ) AS backend_can_finalize,

    has_function_privilege(
        'authenticated',
        'public.finalize_loyverse_connection(text,text,text,integer)',
        'EXECUTE'
    ) AS users_can_finalize,

    has_function_privilege(
        'anon',
        'public.finalize_loyverse_connection(text,text,text,integer)',
        'EXECUTE'
    ) AS anonymous_can_finalize;
