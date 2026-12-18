-module(otp_store).
-behaviour(gen_server).
-export([start_link/0, request/1, verify/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-define(TTL, 300).          %% kode berlaku 5 menit
-define(COOLDOWN, 60).      %% jeda antar permintaan
-define(WINDOW, 3600).      %% jendela pembatasan
-define(MAX_SEND, 5).       %% maksimal kode per jendela
-define(MAX_ATTEMPTS, 5).   %% maksimal salah per kode

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

request(Key)      -> gen_server:call(?MODULE, {request, Key}).
verify(Key, Code) -> gen_server:call(?MODULE, {verify, Key, Code}).

%% Semua operasi lewat satu proses, jadi otomatis atomik (tidak ada race).
init([]) ->
    erlang:send_after(60000, self(), cleanup),
    {ok, #{secret => crypto:strong_rand_bytes(32), data => #{}}}.

handle_call({request, Key}, _From, S = #{data := D, secret := Secret}) ->
    Now = now_s(),
    Old = maps:get(Key, D, #{sent => []}),
    Sent = [T || T <- maps:get(sent, Old), Now - T < ?WINDOW],
    case Sent of
        [Last | _] when Now - Last < ?COOLDOWN ->
            {reply, {error, cooldown, ?COOLDOWN - (Now - Last)}, S};
        _ when length(Sent) >= ?MAX_SEND ->
            {reply, {error, limit, ?WINDOW - (Now - lists:last(Sent))}, S};
        _ ->
            Code = generate(),
            Entry = #{sent => [Now | Sent], hash => hash(Secret, Key, Code),
                      expires => Now + ?TTL, attempts => 0},
            {reply, {ok, Code, ?TTL}, S#{data := D#{Key => Entry}}}
    end;

handle_call({verify, Key, Code}, _From, S = #{data := D, secret := Secret}) ->
    Now = now_s(),
    case maps:find(Key, D) of
        {ok, E = #{hash := Hash, expires := Exp, attempts := A}} when Now < Exp ->
            case crypto:hash_equals(Hash, hash(Secret, Key, Code)) of
                true ->
                    %% sekali pakai: hapus kode, riwayat kirim tetap disimpan
                    {reply, ok, S#{data := D#{Key := consume(E)}}};
                false when A + 1 >= ?MAX_ATTEMPTS ->
                    {reply, {error, locked}, S#{data := D#{Key := consume(E)}}};
                false ->
                    {reply, {error, invalid}, S#{data := D#{Key := E#{attempts := A + 1}}}}
            end;
        _ ->
            {reply, {error, expired}, S}
    end.

handle_cast(_Msg, S) -> {noreply, S}.

handle_info(cleanup, S = #{data := D}) ->
    Now = now_s(),
    Keep = fun(_K, #{sent := [Last | _]}) -> Now - Last < ?WINDOW end,
    erlang:send_after(60000, self(), cleanup),
    {noreply, S#{data := maps:filter(Keep, D)}};
handle_info(_Msg, S) -> {noreply, S}.

consume(E) -> maps:without([hash, expires, attempts], E).

%% 6 digit dari CSPRNG
generate() ->
    <<N:64>> = crypto:strong_rand_bytes(8),
    iolist_to_binary(io_lib:format("~6..0b", [N rem 1000000])).

%% yang disimpan hanya HMAC, bukan kode aslinya
hash(Secret, Key, Code) ->
    crypto:mac(hmac, sha256, Secret, [Key, 0, Code]).

now_s() -> erlang:monotonic_time(second).
