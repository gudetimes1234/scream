-module(scream_ffi).

-export([sax_xml/3, with_heap_for/2]).

%% Run `Fun` with this process's minimum heap size raised to one word per
%% byte of input, then put it back, even if `Fun` raises.
%%
%% A parse keeps every node it makes until the end, so the generational
%% collector's bet (most data dies young) always loses: each major collection
%% copies the whole tree built so far, and the heap grows in small steps. On a
%% 415 KB page that's 66 major collections copying about 26 MB to build a
%% 2.1 MB tree. With the minimum raised, the first collection during the parse
%% grows the heap to the size it needs, and nearly all the others never
%% happen: the parse takes half the time.
%%
%% No collection is forced here. Forcing one would cost the caller a full
%% copy of everything else it holds, which made small parses in a busy
%% process about 18 times slower.
with_heap_for(Input, Fun) ->
    Old = erlang:process_flag(min_heap_size, byte_size(Input)),
    try
        Fun()
    after
        erlang:process_flag(min_heap_size, Old)
    end.

%% Parse XML with OTP's xmerl SAX parser, folding the same Gleam
%% `htmgrrrl.SaxEvent` values that htmgrrrl gives for HTML.
%%
%% Only the events scream builds trees from are forwarded: element starts and
%% ends, and character data (CDATA content arrives as characters too). Entity
%% declarations make parsing fail and external entities are never fetched, so
%% a hostile feed can't read files or expand into gigabytes.
sax_xml(Xml, Initial, Fun) ->
    EventFun = fun(Event, Location, State) ->
        case convert_event(Event) of
            {ok, Converted} -> Fun(State, line(Location), Converted);
            skip -> State
        end
    end,
    Options = [
        {event_fun, EventFun},
        {event_state, Initial},
        {external_entities, none},
        disallow_entities,
        {discard_ws_before_xml_document, true}
    ],
    try xmerl_sax_parser:stream(Xml, Options) of
        {ok, State, _Rest} -> {ok, State};
        _ -> {error, nil}
    catch
        _:_ -> {error, nil}
    end.

line({_Location, _Entity, Line}) when is_integer(Line) -> Line;
line(_) -> 0.

convert_event({startElement, Uri, LocalName, {Prefix, QLocal}, Attributes}) ->
    {ok,
        {start_element, bin(Uri), bin(LocalName), {bin(Prefix), bin(QLocal)},
            lists:map(fun convert_attribute/1, Attributes)}};
convert_event({endElement, Uri, LocalName, {Prefix, QLocal}}) ->
    {ok, {end_element, bin(Uri), bin(LocalName), {bin(Prefix), bin(QLocal)}}};
convert_event({characters, Content}) ->
    {ok, {characters, bin(Content)}};
convert_event(_) ->
    skip.

convert_attribute({Uri, Prefix, Name, Value}) ->
    {attribute, bin(Uri), bin(Prefix), bin(Name), bin(Value)}.

bin(Value) when is_binary(Value) -> Value;
bin(Value) when is_list(Value) -> unicode:characters_to_binary(Value);
bin(_) -> <<>>.
