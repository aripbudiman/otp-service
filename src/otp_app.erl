-module(otp_app).
-behaviour(application).
-behaviour(supervisor).
-export([start/2, stop/1, init/1, start_http/0]).

start(_Type, _Args) ->
    supervisor:start_link({local, otp_sup}, ?MODULE, []).

stop(_State) -> ok.

init([]) ->
    Children = [
        #{id => store, start => {otp_store, start_link, []}},
        #{id => http,  start => {?MODULE, start_http, []}}
    ],
    {ok, {#{strategy => one_for_one, intensity => 5, period => 10}, Children}}.

start_http() ->
    Key = os:getenv("API_KEY", ""),
    %% gagal start kalau API_KEY kosong / terlalu pendek
    true = length(Key) >= 16,
    persistent_term:put(otp_api_key, list_to_binary(Key)),
    Port = list_to_integer(os:getenv("PORT", "8080")),
    {ok, Ip} = inet:parse_address(os:getenv("BIND", "127.0.0.1")),
    inets:start(httpd, [{port, Port},
                        {bind_address, Ip},
                        {server_name, "otp"},
                        {server_root, "/tmp"},
                        {document_root, "/tmp"},
                        {max_body_size, 2048},
                        {modules, [otp_http]}], stand_alone).
