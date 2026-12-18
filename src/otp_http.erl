-module(otp_http).
-export([do/1]).
-include_lib("inets/include/httpd.hrl").

do(#mod{method = Method, request_uri = Uri, parsed_header = Headers, entity_body = Body}) ->
    Given = list_to_binary(proplists:get_value("x-api-key", Headers, "")),
    Expected = persistent_term:get(otp_api_key),
    Authorized = byte_size(Given) =:= byte_size(Expected)
                 andalso crypto:hash_equals(Expected, Given),
    {Status, Json} =
        case Authorized of
            false -> {401, error_json("unauthorized")};
            true  -> route(Method, Uri, params(Headers, Body))
        end,
    Head = [{code, Status},
            {content_type, "application/json"},
            {content_length, integer_to_list(iolist_size(Json))}],
    {break, [{response, {response, Head, [binary_to_list(iolist_to_binary(Json))]}}]}.

route("POST", "/otp/request", #{<<"key">> := Key}) when byte_size(Key) > 0 ->
    case otp_store:request(Key) of
        {ok, Code, Ttl} ->
            {200, ["{\"code\":\"", Code, "\",\"expires_in\":", integer_to_list(Ttl), "}"]};
        {error, Reason, Wait} ->
            {429, ["{\"error\":\"", atom_to_list(Reason),
                   "\",\"retry_after\":", integer_to_list(Wait), "}"]}
    end;
route("POST", "/otp/verify", #{<<"key">> := Key, <<"code">> := Code}) ->
    case otp_store:verify(Key, Code) of
        ok -> {200, "{\"valid\":true}"};
        {error, Reason} -> {422, error_json(atom_to_list(Reason))}
    end;
route(_, _, _) ->
    {400, error_json("bad_request")}.

%% Body boleh JSON (application/json) atau form (application/x-www-form-urlencoded).
params(Headers, Body) ->
    CT = string:lowercase(proplists:get_value("content-type", Headers, "")),
    try list_to_binary(Body) of
        Bin ->
            case lists:prefix("application/json", CT) of
                true  -> json_params(Bin);
                false -> form_params(Bin)
            end
    catch _:_ -> #{}
    end.

form_params(Bin) ->
    case uri_string:dissect_query(Bin) of
        L when is_list(L) -> maps:from_list([P || {_, V} = P <- L, is_binary(V)]);
        _ -> #{}
    end.

%% Parser JSON kecil: hanya objek datar ({"key":"...","code":"..."}).
%% Nilai string/angka diambil, true/false/null diabaikan, selain itu ditolak.
%% (Erlang/OTP < 27 belum punya modul json bawaan.)
json_params(Bin) ->
    try
        {Map, Rest} = j_obj(j_ws(Bin)),
        <<>> = j_ws(Rest),
        Map
    catch _:_ -> #{}
    end.

j_obj(<<${, R/binary>>) ->
    case j_ws(R) of
        <<$}, R1/binary>> -> {#{}, R1};
        B -> j_pairs(B, #{})
    end.

j_pairs(B, M) ->
    {K, R1} = j_str(B),
    <<$:, R2/binary>> = j_ws(R1),
    {V, R3} = j_val(j_ws(R2)),
    M1 = case V of undefined -> M; _ -> M#{K => V} end,
    case j_ws(R3) of
        <<$,, R4/binary>> -> j_pairs(j_ws(R4), M1);
        <<$}, R4/binary>> -> {M1, R4}
    end.

j_val(<<$", _/binary>> = B) -> j_str(B);
j_val(<<"true", R/binary>>)  -> {undefined, R};
j_val(<<"false", R/binary>>) -> {undefined, R};
j_val(<<"null", R/binary>>)  -> {undefined, R};
j_val(B) -> j_num(B, <<>>).

j_num(<<C, R/binary>>, A) when (C >= $0 andalso C =< $9); C =:= $-; C =:= $+;
                               C =:= $.; C =:= $e; C =:= $E ->
    j_num(R, <<A/binary, C>>);
j_num(R, A) when byte_size(A) > 0 -> {A, R}.

j_str(<<$", R/binary>>) -> j_str(R, <<>>).

j_str(<<$", R/binary>>, A) -> {A, R};
j_str(<<$\\, E, R/binary>>, A) when E =:= $"; E =:= $\\; E =:= $/ ->
    j_str(R, <<A/binary, E>>);
j_str(<<$\\, $n, R/binary>>, A) -> j_str(R, <<A/binary, $\n>>);
j_str(<<$\\, $r, R/binary>>, A) -> j_str(R, <<A/binary, $\r>>);
j_str(<<$\\, $t, R/binary>>, A) -> j_str(R, <<A/binary, $\t>>);
j_str(<<$\\, $b, R/binary>>, A) -> j_str(R, <<A/binary, $\b>>);
j_str(<<$\\, $f, R/binary>>, A) -> j_str(R, <<A/binary, $\f>>);
j_str(<<$\\, $u, H:4/binary, R/binary>>, A) ->
    U = unicode:characters_to_binary([binary_to_integer(H, 16)]),
    true = is_binary(U),
    j_str(R, <<A/binary, U/binary>>);
j_str(<<C, R/binary>>, A) when C >= 32 -> j_str(R, <<A/binary, C>>).

j_ws(<<C, R/binary>>) when C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r -> j_ws(R);
j_ws(B) -> B.

error_json(Reason) -> ["{\"error\":\"", Reason, "\"}"].
