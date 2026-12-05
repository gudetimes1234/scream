-module(scream_test_ffi).

-export([min_heap_size/0]).

min_heap_size() ->
    {min_heap_size, Words} = erlang:process_info(self(), min_heap_size),
    Words.
