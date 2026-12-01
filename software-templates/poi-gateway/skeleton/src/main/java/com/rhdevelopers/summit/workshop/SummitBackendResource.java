package com.rhdevelopers.summit.workshop;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;

import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;
import jakarta.annotation.PostConstruct;

import com.rhdevelopers.summit.workshop.BackendRegistry.Backend;
import com.rhdevelopers.summit.workshop.BackendRegistry.Coordinates;

@Path("fake/")
public class SummitBackendResource {

    private static final ObjectMapper OBJECT_MAPPER = new JsonMapper();

    public static final Backend SUMMIT_BACKEND_INFO = new Backend(
        "summit-backend",
        "Red Hat Summit POI",
        new Coordinates(0.0, 0.0),
        4
    );
    
    public static final List<PoiRecord> SUMMIT_POI_RECORDS = new ArrayList<>();

    @PostConstruct
    void initializePoiRecords() {
        SUMMIT_POI_RECORDS.add(new PoiRecord("Red Hat Headquarters", "Raleigh,NC,USA", List.of(35.787743, -78.644257)));
        SUMMIT_POI_RECORDS.add(new PoiRecord("Red Hat Summit","Boston,MA,USA", List.of(42.361145, -71.057083)));
    }

    @GET
    @Path("ws/info")
    public Response getInfo() throws IOException {
        return Response.ok(
            OBJECT_MAPPER.writeValueAsString(SUMMIT_BACKEND_INFO),
            MediaType.APPLICATION_JSON
        ).build();
    }

    @GET
    @Path("poi/find/all")
    public Response getAllDataPoints() throws IOException {
        return Response.ok(
            OBJECT_MAPPER.writeValueAsString(SUMMIT_POI_RECORDS),
            MediaType.APPLICATION_JSON
        ).build();
    }

    @GET
    @Path("poi/find/{id}")
    public Response getOneDataPoint(@PathParam("id") int id) throws IOException {
        if(id < 0 || id >= SUMMIT_POI_RECORDS.size()) {
            return Response.status(Response.Status.NOT_FOUND)
                .entity("no data point with id "+id+" found").build();
        }
        return Response.ok(
            OBJECT_MAPPER.writeValueAsString(SUMMIT_POI_RECORDS.get(id)),
            MediaType.APPLICATION_JSON
        ).build();
    }

    //Uncomment the Java method below to add an API endpoint to add your own data points.
    
    /*
    @POST
    @Path("poi/add/point")
    public Response loadCustomPoi(PoiRecord record) {
        SUMMIT_POI_RECORDS.add(record);
        return Response.created(
            UriBuilder.fromPath("fake/poi/find/"+(SUMMIT_POI_RECORDS.size()-1)).build()
        ).entity("inserted custom data point").build();
    }
    */

    //How to use it:
    //The coordinates number array in the JSON snippet is specified [lat,lng] -> so latitude first, then longitude.
    //1. You can retrieve the GPS coordinates e.g. for your home town or some other city from here https://www.latlong.net/
    //2. You can use curl to send the actual POST request against the gateway's API endpoint like so

    /*
    curl --location 'http://localhost:8080/fake/poi/add/point/' \
    --header 'Content-Type: application/json' \
    --data '{
    "name":"Milano, Italy",
    "description":"example city",
    "coordinates":[45.464203,9.189982]
    }'
    */
    

}
