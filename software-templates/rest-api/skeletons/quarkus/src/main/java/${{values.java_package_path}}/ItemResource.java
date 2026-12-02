package ${{values.java_package_name}};

import java.net.URI;
import java.util.Collection;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

import jakarta.validation.Valid;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.PUT;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.core.Response;

/** CRUD for items, kept in memory (they are gone after a restart). */
@Path("/api/items")
public class ItemResource {

    private static final Map<Long, Item> ITEMS = new ConcurrentHashMap<>();
    private static final AtomicLong NEXT_ID = new AtomicLong();

    static {
        add(new Item(null, "Coffee mug", "White, 300 ml"));
        add(new Item(null, "Notebook", "A5, dotted"));
    }

    private static Item add(Item item) {
        Item stored = item.withId(NEXT_ID.incrementAndGet());
        ITEMS.put(stored.id(), stored);
        return stored;
    }

    @GET
    public Collection<Item> list() {
        return ITEMS.values();
    }

    @GET
    @Path("/{id}")
    public Item get(long id) {
        Item item = ITEMS.get(id);
        if (item == null) {
            throw new NotFoundException();
        }
        return item;
    }

    @POST
    public Response create(@Valid Item item) {
        Item stored = add(item);
        return Response.created(URI.create("/api/items/" + stored.id())).entity(stored).build();
    }

    @PUT
    @Path("/{id}")
    public Item update(long id, @Valid Item item) {
        if (!ITEMS.containsKey(id)) {
            throw new NotFoundException();
        }
        Item stored = item.withId(id);
        ITEMS.put(id, stored);
        return stored;
    }

    @DELETE
    @Path("/{id}")
    public Response delete(long id) {
        if (ITEMS.remove(id) == null) {
            throw new NotFoundException();
        }
        return Response.noContent().build();
    }
}
