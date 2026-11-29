-module(scream_ffi).

-export([sax_xml/3]).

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
