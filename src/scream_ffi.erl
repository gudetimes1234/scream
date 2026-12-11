-module(scream_ffi).

-export([sax_xml/3, with_heap_for/2, lower_name/1, same_name/2,
         find_attribute/2, has_word/2, collapse_whitespace/1]).

%% Lowercase a name. A name with no byte outside ASCII and no `A`-`Z` (nearly
%% every HTML name) is returned as the very same binary, without a copy; any
%% other name goes through `string:lowercase/1`.
lower_name(Name) ->
    case plain_lower(Name) of
        true -> Name;
        false -> string:lowercase(Name)
    end.

plain_lower(<<C, Rest/binary>>) when C < 128, (C < $A orelse C > $Z) ->
    plain_lower(Rest);
plain_lower(<<>>) ->
    true;
plain_lower(_) ->
    false.

%% Whether `Name`, lowercased as `lower_name/1` would, equals `Lower`, which
%% must already be lowercase. Nothing is allocated unless `Name` holds a byte
%% outside ASCII, and a different name is usually told apart at its first
%% byte: up to the first byte outside ASCII, lowercasing `Name` only turns
%% `A`-`Z` into `a`-`z`, so each byte can be compared as it comes.
same_name(Lower, Lower) ->
    true;
same_name(<<C, _/binary>>, <<L, _/binary>>) when
    C =/= L, C < 128, (C < $A orelse C > $Z)
->
    %% The first bytes differ, and lowercasing would not change this one.
    false;
same_name(Name, Lower) ->
    same_name(Name, Lower, Name, Lower).

same_name(<<C, Cs/binary>>, <<C, Ls/binary>>, Name, Lower) when
    C < 128, (C < $A orelse C > $Z)
->
    same_name(Cs, Ls, Name, Lower);
same_name(<<C, Cs/binary>>, <<L, Ls/binary>>, Name, Lower) when
    C >= $A, C =< $Z, C + 32 =:= L
->
    same_name(Cs, Ls, Name, Lower);
same_name(<<C, _/binary>>, _, Name, Lower) when C >= 128 ->
    string:lowercase(Name) =:= Lower;
same_name(<<>>, <<>>, _, _) ->
    true;
same_name(_, _, _, _) ->
    false.

%% The value of the first attribute whose name is `Lower` in any case, as
%% `{ok, Value}`, or `{error, nil}`. `Lower` must already be lowercase.
find_attribute([{Lower, Value} | _], Lower) ->
    {ok, Value};
find_attribute([{<<C, _/binary>>, _} | Rest], <<L, _/binary>> = Lower) when
    C =/= L, C < 128, (C < $A orelse C > $Z)
->
    %% The first bytes differ, and lowercasing would not change this one.
    find_attribute(Rest, Lower);
find_attribute([{Name, Value} | Rest], Lower) ->
    case same_name(Name, Lower, Name, Lower) of
        true -> {ok, Value};
        false -> find_attribute(Rest, Lower)
    end;
find_attribute([], _) ->
    {error, nil}.

%% Whether `Word` is one of the words of `Text`, where words are separated by
%% runs of space, tab, newline and carriage return. An empty `Word`, or one
%% holding a separator, is never a word. Walks the bytes of `Text` once,
%% comparing only at the start of each word, and allocates nothing (the
%% binaries it matches on stay match contexts).
has_word(Text, Word) ->
    Word =/= <<>> andalso plain_word(Word) andalso
        scan_words(byte_size(Word), Word, Text).

plain_word(<<C, _/binary>>) when C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r ->
    false;
plain_word(<<_, Rest/binary>>) ->
    plain_word(Rest);
plain_word(<<>>) ->
    true.

scan_words(Len, Word, <<C, Rest/binary>>) when
    C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r
->
    scan_words(Len, Word, Rest);
scan_words(_, _, <<>>) ->
    false;
scan_words(Len, Word, Text) ->
    case Text of
        <<Word:Len/binary>> ->
            true;
        <<Word:Len/binary, C, _/binary>> when
            C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r
        ->
            true;
        _ ->
            scan_words(Len, Word, skip_word(Text))
    end.

skip_word(<<C, _/binary>> = Text) when
    C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r
->
    Text;
skip_word(<<_, Rest/binary>>) ->
    skip_word(Rest);
skip_word(<<>> = Text) ->
    Text.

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

%% Replace every run of HTML whitespace (space, tab, newline, carriage return,
%% form feed) with one space, as a browser does outside `pre`. Other spaces,
%% such as the no-break space, are kept.
collapse_whitespace(Text) ->
    re:replace(Text, <<"[ \\t\\n\\r\\f]+">>, <<" ">>,
               [global, {return, binary}]).
